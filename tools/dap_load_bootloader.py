#!/usr/bin/env python3
"""Replace Zynq-7020 boot RAM through CMSIS-DAP and optionally restart."""

from __future__ import annotations

import argparse
import pathlib
import time

try:
    from pyocd.core.helpers import ConnectHelper
except ImportError as exc:
    raise SystemExit(
        "pyOCD is required. Install it with: python -m pip install pyocd"
    ) from exc

try:
    from .m3e_pyocd_target import session_options
except ImportError:
    from m3e_pyocd_target import session_options


BOOT_BASE = 0x0000_0000
BOOT_BYTES = 4096
HALT_BITS = (1 << 17) | (1 << 1)  # S_HALT and C_HALT


def parse_frequency(value: str) -> int:
    text = value.strip().lower()
    multiplier = 1
    if text.endswith("hz"):
        text = text[:-2].strip()
    if text.endswith("k"):
        multiplier = 1_000
        text = text[:-1]
    elif text.endswith("m"):
        multiplier = 1_000_000
        text = text[:-1]
    return int(float(text) * multiplier)


def one_probe(unique_id: str | None):
    probes = ConnectHelper.get_all_connected_probes(blocking=False)
    if unique_id is not None:
        probes = [p for p in probes if unique_id.lower() in p.unique_id.lower()]
    if not probes:
        raise RuntimeError("No matching CMSIS-DAP probe was found.")
    if len(probes) > 1:
        names = ", ".join(probe.unique_id for probe in probes)
        raise RuntimeError(
            f"Multiple probes matched; pass --probe with one of: {names}"
        )
    return probes[0]


def load_once(args, image: bytes, words: list[int], probe) -> None:
    options = session_options(parse_frequency(args.frequency))

    with ConnectHelper.session_with_chosen_probe(
        unique_id=probe.unique_id,
        options=options,
    ) as session:
        target = session.target
        target.reset_and_halt()
        target.flush()
        dhcsr = int(target.read32(0xE000_EDF0))
        if (dhcsr & HALT_BITS) != HALT_BITS:
            raise RuntimeError(
                f"The CPU could not be held halted (DHCSR=0x{dhcsr:08X})."
            )

        for index, word in enumerate(words):
            target.write32(BOOT_BASE + index * 4, word)
            target.flush()
            time.sleep(0.002)

        for index, expected in enumerate(words):
            actual = int(target.read32(BOOT_BASE + index * 4))
            if actual != expected:
                address = BOOT_BASE + index * 4
                raise RuntimeError(
                    f"Boot RAM verify failed at 0x{address:08X}: "
                    f"expected 0x{expected:08X}, read 0x{actual:08X}."
                )

        print(
            f"Loaded and verified {len(image)} bytes at 0x{BOOT_BASE:08X}; "
            "this update is volatile across FPGA reconfiguration."
        )
        if not args.no_run:
            target.reset()
            target.flush()
            time.sleep(0.05)
            print("Core reset; executing the updated boot RAM image.")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("image", type=pathlib.Path)
    parser.add_argument("--probe", help="CMSIS-DAP unique ID or substring")
    parser.add_argument("--frequency", default="500k", help="SWD clock")
    parser.add_argument(
        "--no-run",
        action="store_true",
        help="leave the target halted after loading and verification",
    )
    args = parser.parse_args()

    image = args.image.read_bytes()
    if len(image) < 8:
        raise SystemExit("Bootloader image is too small for a vector table.")
    if len(image) > BOOT_BYTES:
        raise SystemExit(
            f"Bootloader is {len(image)} bytes; boot RAM is {BOOT_BYTES} bytes."
        )

    padded = image + bytes((-len(image)) % 4)
    words = [
        int.from_bytes(padded[offset : offset + 4], "little")
        for offset in range(0, len(padded), 4)
    ]
    probe = one_probe(args.probe)
    last_error = None
    for attempt in range(3):
        try:
            load_once(args, image, words, probe)
            return
        except Exception as error:
            last_error = error
            if attempt != 2:
                time.sleep(0.15)
    raise last_error


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(f"FAILED: {error}")
        raise SystemExit(1)
