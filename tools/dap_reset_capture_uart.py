#!/usr/bin/env python3
"""Reset M3E through CMSIS-DAP and save the complete application UART output."""

from __future__ import annotations

import argparse
import pathlib
import time

import serial
from pyocd.core.helpers import ConnectHelper

try:
    from .m3e_pyocd_target import session_options
except ImportError:
    from m3e_pyocd_target import session_options


DEFAULT_EXPECTED = (
    b"Pi (50 decimal places): "
    b"3.14159265358979323846264338327950288419716939937510\r\n"
)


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
    parser.add_argument("--port", default="COM4")
    parser.add_argument("--baud", type=int, default=115200)
    parser.add_argument("--probe")
    parser.add_argument("--frequency", default="500k")
    parser.add_argument("--timeout", type=float, default=30.0)
    parser.add_argument("--idle-timeout", type=float, default=1.0)
    parser.add_argument("--settle-time", type=float, default=0.5)
    parser.add_argument(
        "--expected",
        help="ASCII completion marker (defaults to the Pi-50 result line)",
    )
    parser.add_argument(
        "--output",
        type=pathlib.Path,
        default=pathlib.Path("synth/z7020/impl/pi50_dap_reset.log"),
    )
    args = parser.parse_args()
    expected = (
        args.expected.encode("ascii")
        if args.expected is not None
        else DEFAULT_EXPECTED
    )

    probes = ConnectHelper.get_all_connected_probes(blocking=False)
    if args.probe:
        probes = [
            probe for probe in probes
            if args.probe.lower() in probe.unique_id.lower()
        ]
    if len(probes) != 1:
        raise SystemExit("Select exactly one CMSIS-DAP probe with --probe.")

    options = session_options(parse_frequency(args.frequency))
    received = bytearray()
    reset_at = None
    first_byte_at = None
    complete_at = None
    with serial.Serial(
        args.port,
        args.baud,
        timeout=0.1,
        write_timeout=0.1,
    ) as uart:
        uart.dtr = False
        uart.rts = False
        uart.reset_input_buffer()

        with ConnectHelper.session_with_chosen_probe(
            unique_id=probes[0].unique_id,
            options=options,
        ) as session:
            # Park the core at its reset vector first, then clear C_HALT
            # directly. Calling pyOCD's resume() is not sufficient when the
            # debug status also contains S_LOCKUP, and issuing SYSRESETREQ
            # after releasing a running core races with the bootloader's first
            # QSPI transaction.
            session.target.reset_and_halt()
            session.target.flush()
            session.target.write32(0xE000_EDF0, 0xA05F_0000)
            session.target.flush()
            reset_at = time.monotonic()

        deadline = time.monotonic() + args.timeout
        last_byte_at = None
        while time.monotonic() < deadline:
            data = uart.read(256)
            if data:
                received.extend(data)
                if first_byte_at is None:
                    first_byte_at = time.monotonic()
                last_byte_at = time.monotonic()
                if expected in received and complete_at is None:
                    complete_at = time.monotonic()
            if complete_at is not None:
                if time.monotonic() - complete_at >= args.settle_time:
                    break
            elif last_byte_at is not None:
                if time.monotonic() - last_byte_at >= args.idle_timeout:
                    break

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_bytes(received)
    print(f"UART_BYTES={len(received)}")
    print(f"UART_HEX={received.hex(' ').upper()}")
    print(
        f"UART_TEXT={received.decode('ascii', errors='backslashreplace')}",
        end="",
    )
    print(f"LOG={args.output.resolve()}")
    if first_byte_at is not None:
        print(
            f"RESET_TO_FIRST_BYTE_MS="
            f"{(first_byte_at - reset_at) * 1000.0:.1f}"
        )
    if complete_at is not None:
        print(
            f"RESET_TO_COMPLETE_MS="
            f"{(complete_at - reset_at) * 1000.0:.1f}"
        )
    print(f"PI_OUTPUT_PASS={'1' if expected in received else '0'}")
    if expected not in received:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
