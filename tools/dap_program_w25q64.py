#!/usr/bin/env python3
"""Erase, program, and verify the Tang-20K W25Q64 through CMSIS-DAP."""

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
CONTROL_ENABLE_QUAD = 6
CONTROL_RESET = 8

STATUS_BUSY = 1 << 0
STATUS_ERROR = 1 << 1
STATUS_QUAD_ENABLED = 1 << 2
STATUS_SR1_SHIFT = 8

W25Q64_JEDEC_ID = 0x00EF_4017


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


def enable_quad_mode(target):
    target.write32(QSPI_FLASH_CONTROL, CONTROL_KEY | CONTROL_ENABLE_QUAD)
    status = wait_ready(target, 2.0)
    if not (status & STATUS_QUAD_ENABLED):
        raise RuntimeError("W25Q64 QE did not read back as set.")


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
    # Keep one AP write per CMSIS-DAP packet. The educational MEM-AP is
    # single-outstanding and can lose pipelined writes at packet boundaries.
    for index, word in enumerate(words):
        target.write32(XIP_BASE + (index * 4), word)
        target.flush()
        # The AP posted-write completion and the flash engine's final AHB
        # response occupy adjacent bus cycles. Give the debug bridge a short
        # idle interval before the next AP transaction.
        time.sleep(0.005)
        if (index & 0xF) == 0xF:
            # Keep a full software guard interval after each page program even
            # though the controller polls BUSY internally.
            time.sleep(0.500)
        wait_ready(target, 5.0)
        if (index & 15) == 15:
            percent = min(
                100, ((index + 1) * 4 * 100) // len(block_image)
            )
            print(f"  program {percent:3d}%")


def reset_and_verify_halt(target):
    # A plain halt request on an image that is already executing from an
    # erased or partially programmed flash window can leave the core locked up.
    # Reset first so execution stops on the RAM boot stub at address zero.
    target.reset_and_halt()
    target.flush()
    if not target.selected_core.is_halted():
        dhcsr = int(target.read32(0xE000_EDF0))
        raise RuntimeError(
            f"The CPU could not be held halted (DHCSR=0x{dhcsr:08X})."
        )


def verify_image(target, image: bytes):
    words = words_from_bytes(image)
    chunk_words = 16
    print("Verifying programmed image")
    for word_offset in range(0, len(words), chunk_words):
        expected = words[word_offset:word_offset + chunk_words]
        address = XIP_BASE + (word_offset * 4)
        # The educational MEM-AP can repeat the last word when a block read
        # crosses the 16-byte XIP line boundary. Use one AP read per word for
        # deterministic verification.
        actual = [
            int(target.read32(address + index * 4))
            for index in range(len(expected))
        ]
        if actual != expected:
            for index, (want, got) in enumerate(zip(expected, actual)):
                if want != got:
                    mismatch = address + (index * 4)
                    raise RuntimeError(
                        f"Verify failed at 0x{mismatch:08X}: "
                        f"expected 0x{want:08X}, read 0x{got:08X}"
                    )
            raise RuntimeError("Verify failed with a length mismatch.")
    print("Verify passed")


def parse_args():
    parser = argparse.ArgumentParser(
        description="Program a W25Q64 attached to the Tang-20K QSPI pins "
                    "through a CMSIS-DAP probe."
    )
    parser.add_argument("image", type=pathlib.Path, help="binary image")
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
    return parser.parse_args()


def main():
    args = parse_args()
    image = args.image.read_bytes()
    probe = one_probe(args.probe)

    options = {
        "target_override": "cortex_m",
        "frequency": parse_frequency(args.frequency),
        "connect_mode": "attach",
    }
    with ConnectHelper.session_with_chosen_probe(
        unique_id=probe.unique_id,
        options=options,
    ) as session:
        target = session.board.target
        reset_and_verify_halt(target)
        reset_flash(target)

        jedec_id = read_jedec_id(target)
        print(f"W25Q64 JEDEC ID: 0x{jedec_id:06X}")
        if jedec_id != W25Q64_JEDEC_ID:
            raise RuntimeError(
                f"Unexpected JEDEC ID 0x{jedec_id:06X}; "
                f"expected 0x{W25Q64_JEDEC_ID:06X}."
            )

        enable_quad_mode(target)
        print("W25Q64 quad I/O enabled")
        program_image(target, image, not args.no_erase, args.timeout)
        if not args.no_verify:
            # Reset before verification so the core and flash controller start
            # from a clean cache/line state after programming.
            reset_and_verify_halt(target)
            verify_image(target, image)
            reset_and_verify_halt(target)

        if not args.no_run:
            reset_and_verify_halt(target)
            target.resume()
            print("Target reset and resumed into the flash boot stub.")


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        message = str(error) or error.__class__.__name__
        print(f"FAILED: {message}", file=sys.stderr)
        raise SystemExit(1)
