#!/usr/bin/env python3
"""Load an M3E vector-table image into Zynq-7020 RAM and start it via DAP."""

from __future__ import annotations

import argparse
import pathlib

from pyocd.core.helpers import ConnectHelper

try:
    from .m3e_pyocd_target import session_options
except ImportError:
    from m3e_pyocd_target import session_options


RAM_BASE = 0x2000_0000
RAM_BYTES = 16 * 1024


def parse_frequency(value: str) -> int:
    text = value.strip().lower()
    multiplier = 1
    if text.endswith("k"):
        multiplier = 1_000
        text = text[:-1]
    elif text.endswith("m"):
        multiplier = 1_000_000
        text = text[:-1]
    return int(float(text) * multiplier)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("image", type=pathlib.Path)
    parser.add_argument("--probe")
    parser.add_argument("--frequency", default="500k")
    args = parser.parse_args()

    image = args.image.read_bytes()
    if len(image) < 8:
        raise SystemExit("RAM image is too small to contain a vector table.")
    padded = image + bytes((-len(image)) % 4)
    if len(padded) > RAM_BYTES:
        raise SystemExit("RAM image exceeds the 16 KiB load window.")

    probes = ConnectHelper.get_all_connected_probes(blocking=False)
    if args.probe:
        probes = [
            probe for probe in probes
            if args.probe.lower() in probe.unique_id.lower()
        ]
    if len(probes) != 1:
        raise SystemExit(
            "Select exactly one CMSIS-DAP probe with --probe."
        )

    initial_sp = int.from_bytes(image[0:4], "little")
    reset_handler = int.from_bytes(image[4:8], "little") & ~1
    words = [
        int.from_bytes(padded[offset:offset + 4], "little")
        for offset in range(0, len(padded), 4)
    ]

    options = session_options(parse_frequency(args.frequency))
    with ConnectHelper.session_with_chosen_probe(
        unique_id=probes[0].unique_id,
        options=options,
    ) as session:
        target = session.target
        target.halt()
        target.flush()
        for index, word in enumerate(words):
            target.write_memory_block32(
                RAM_BASE + index * 4, [word]
            )
        target.write32(0xE000_ED08, RAM_BASE)  # VTOR
        target.write_core_register("sp", initial_sp)
        target.write_core_register("pc", reset_handler)
        target.flush()
        target.resume()
        print(
            f"Loaded {len(image)} bytes at 0x{RAM_BASE:08X}; "
            f"SP=0x{initial_sp:08X}, PC=0x{reset_handler:08X}"
        )


if __name__ == "__main__":
    main()
