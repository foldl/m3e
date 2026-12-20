#!/usr/bin/env python3
"""Erase, program, and verify an M3E W25Q64 through CMSIS-DAP."""

from __future__ import annotations

import argparse
import pathlib
import sys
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


QSPI_BASE = 0x4000_0000
QSPI_ADDRESS = QSPI_BASE + 0x010
QSPI_FLASH_CONTROL = QSPI_BASE + 0x028
QSPI_FLASH_STATUS = QSPI_BASE + 0x02C
QSPI_FLASH_ID = QSPI_BASE + 0x030

XIP_BASE = 0x0001_0000
XIP_SIZE = 0x0080_0000
SECTOR_SIZE = 0x1000
PROGRAM_BLOCK_SIZE = 256

CONTROL_KEY = 0x8000_0000
CONTROL_ERASE_4K = 1
CONTROL_READ_ID = 5
CONTROL_RESET = 8

STATUS_BUSY = 1 << 0
STATUS_ERROR = 1 << 1
STATUS_SR1_SHIFT = 8

W25Q64_JEDEC_ID = 0x00EF_4017

TARGETS = {
    "tang-20k": "Tang-20K",
    "zynq7020": "Zynq-7020",
}


def one_probe(unique_id: str | None):
    probes = ConnectHelper.get_all_connected_probes(blocking=False)
    if unique_id is not None:
        probes = [p for p in probes if unique_id.lower() in p.unique_id.lower()]
    if not probes:
        raise RuntimeError("No matching CMSIS-DAP probe was found.")
    if len(probes) > 1:
        names = ", ".join(p.unique_id for p in probes)
        raise RuntimeError(
            f"Multiple probes matched; pass --probe with one of: {names}"
        )
    return probes[0]


def wait_ready(target, timeout: float):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        status = int(target.read32(QSPI_FLASH_STATUS))
        if status & STATUS_ERROR:
            sr1 = (status >> STATUS_SR1_SHIFT) & 0xFF
            raise RuntimeError(
                f"Flash controller reported an error (STATUS=0x{status:08X}, "
                f"SR1=0x{sr1:02X})."
            )
        if not (status & STATUS_BUSY):
            return status
        time.sleep(0.01)
    raise TimeoutError("Timed out waiting for the W25Q64 command to finish.")


def read_jedec_id(target):
    target.write32(QSPI_FLASH_CONTROL, CONTROL_KEY | CONTROL_READ_ID)
    wait_ready(target, 2.0)
    return int(target.read32(QSPI_FLASH_ID))


def reset_flash(target):
    target.write32(QSPI_FLASH_CONTROL, CONTROL_KEY | CONTROL_RESET)
    wait_ready(target, 2.0)
    time.sleep(0.002)


def erase_sector(target, address: int, timeout: float):
    target.write32(QSPI_ADDRESS, address & 0x00FF_FFFF)
    target.write32(QSPI_FLASH_CONTROL, CONTROL_KEY | CONTROL_ERASE_4K)
    wait_ready(target, timeout)
    # tSE is 400 ms maximum. Keep a full guard interval as well as polling the
    # controller because BUSY can still be clear immediately after CS rises,
    # before the flash has entered its self-timed erase.
    time.sleep(0.5)


def words_from_bytes(image: bytes) -> list[int]:
    padded = image + (b"\xFF" * ((-len(image)) & 3))
    return [
        int.from_bytes(padded[index:index + 4], "little")
        for index in range(0, len(padded), 4)
    ]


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


def program_image(target, image: bytes, erase: bool, timeout: float):
    if len(image) > XIP_SIZE:
        raise ValueError(
            f"Image is {len(image)} bytes; the XIP window is {XIP_SIZE} bytes."
        )
    if not image:
        raise ValueError("The input image is empty.")

    if erase:
        end = len(image)
        for offset in range(0, end, SECTOR_SIZE):
            print(f"Erasing flash offset 0x{offset:06X}")
            erase_sector(target, offset, timeout)

    block_image = image + (b"\xFF" * ((-len(image)) % PROGRAM_BLOCK_SIZE))
    words = words_from_bytes(block_image)
    print(
        f"Programming {len(image)} bytes ({len(words)} words) at "
        f"0x{XIP_BASE:08X}"
    )
    for index, word in enumerate(words):
        target.write32(XIP_BASE + (index * 4), word)
        target.flush()
        if ((index + 1) % 64) == 0:
            # AP writes are posted. Let the autonomous page-program/poll FSM
            # finish before issuing the next SWD access to the AP.
            time.sleep(0.020)
            wait_ready(target, timeout)
        if (index & 15) == 15:
            percent = min(
                100, ((index + 1) * 4 * 100) // len(block_image)
            )
            print(f"  program {percent:3d}%")


def reset_and_verify_halt(target):
    # A plain halt request on an image that is already executing from an
    # erased or partially programmed flash window can leave the core locked up.
    # Reset first so execution stops on the target's pre-flash boot path.
    target.reset_and_halt()
    target.flush()
    dhcsr = int(target.read32(0xE000_EDF0))
    # S_LOCKUP can remain set from an attempted boot of blank flash while
    # S_HALT and C_HALT both remain asserted. pyOCD's aggregate is_halted()
    # reports that combination as false, even though DAP memory access and a
    # subsequent reset are safe. Check the architectural halt bits directly.
    halt_bits = (1 << 17) | (1 << 1)  # S_HALT and C_HALT
    if (dhcsr & halt_bits) != halt_bits:
        raise RuntimeError(
            f"The CPU could not be held halted (DHCSR=0x{dhcsr:08X})."
        )


def run_bootloader_qe_setup(target):
    """Run the default bootloader so indirect 6Bh reads find QE enabled."""
    target.reset()
    target.flush()
    time.sleep(0.050)
    target.halt()
    target.flush()


def verify_image(target, image: bytes, strict: bool = True) -> bool:
    words = words_from_bytes(image)
    if strict:
        print("Verifying programmed image")
    for index, expected in enumerate(words):
        address = XIP_BASE + (index * 4)
        actual = int(target.read32(address))
        if actual != expected:
            if strict:
                raise RuntimeError(
                    f"Verify failed at 0x{address:08X}: "
                    f"expected 0x{expected:08X}, read 0x{actual:08X}"
                )
            return False
    if strict:
        print("Verify passed")
    return True


def parse_args():
    parser = argparse.ArgumentParser(
        description="Program a W25Q64 attached to an M3E target through a "
                    "CMSIS-DAP probe."
    )
    parser.add_argument("image", type=pathlib.Path, help="binary image")
    parser.add_argument(
        "--target",
        choices=sorted(TARGETS),
        default="tang-20k",
        help="M3E FPGA target (default: tang-20k)",
    )
    parser.add_argument("--probe", help="CMSIS-DAP unique ID or unique-ID substring")
    parser.add_argument(
        "--frequency", default="500k", help="SWD clock (default: 500k)"
    )
    parser.add_argument(
        "--timeout", type=float, default=5.0,
        help="erase/status timeout in seconds (default: 5)"
    )
    parser.add_argument(
        "--no-erase", action="store_true",
        help="skip sector erase (only valid for erased regions)"
    )
    parser.add_argument(
        "--no-verify", action="store_true", help="skip readback verification"
    )
    parser.add_argument(
        "--no-run", action="store_true", help="leave the target halted after verify"
    )
    parser.add_argument(
        "--verify-only",
        action="store_true",
        help=argparse.SUPPRESS,
    )
    return parser.parse_args()


def main():
    args = parse_args()
    image = args.image.read_bytes()
    probe = one_probe(args.probe)
    target_name = TARGETS[args.target]

    options = session_options(parse_frequency(args.frequency))
    if args.verify_only:
        with ConnectHelper.session_with_chosen_probe(
            unique_id=probe.unique_id,
            options=options,
        ) as session:
            target = session.target
            print(f"Target profile: {target_name}")
            reset_and_verify_halt(target)
            if not args.no_verify:
                verify_image(target, image)
            if not args.no_run:
                target.reset()
                print("Target reset and resumed into the flash boot path.")
        return

    with ConnectHelper.session_with_chosen_probe(
        unique_id=probe.unique_id,
        options=options,
    ) as session:
        target = session.target
        print(f"Target profile: {target_name}")
        run_bootloader_qe_setup(target)
        reset_and_verify_halt(target)
        reset_flash(target)

        jedec_id = read_jedec_id(target)
        print(f"W25Q64 JEDEC ID: 0x{jedec_id:06X}")
        if jedec_id != W25Q64_JEDEC_ID:
            raise RuntimeError(
                f"Unexpected JEDEC ID 0x{jedec_id:06X}; "
                f"expected 0x{W25Q64_JEDEC_ID:06X}."
            )

        print("W25Q64 QE prepared by the default bootloader")
        program_image(target, image, not args.no_erase, args.timeout)

        if not args.no_verify:
            reset_and_verify_halt(target)
            verify_image(target, image)
        if not args.no_run:
            target.reset()
            print("Target reset and resumed into the flash boot path.")


if __name__ == "__main__":
    for attempt in range(3):
        try:
            main()
            break
        except Exception as error:
            message = str(error) or error.__class__.__name__
            transient = "no ack received" in message.lower()
            if transient and attempt < 2:
                print(
                    f"Transient SWD error ({message}); retrying "
                    f"({attempt + 2}/3).",
                    file=sys.stderr,
                )
                time.sleep(0.15)
                continue
            print(f"FAILED: {message}", file=sys.stderr)
            raise SystemExit(1)
