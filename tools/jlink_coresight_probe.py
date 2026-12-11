#!/usr/bin/env python3
"""Exercise the DAP through J-Link's low-level CoreSight API."""

from __future__ import annotations

import argparse
import ctypes
import os
import time

import pylink


def show(label: str, operation):
    try:
        print(f"{label}: 0x{operation():08X}")
    except Exception as exc:  # pylint: disable=broad-except
        print(f"{label}: ERROR {exc}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--serial",
        default=os.environ.get("JLINK_SERIAL"),
        help="J-Link serial number; defaults to JLINK_SERIAL or probe auto-selection",
    )
    parser.add_argument("--delay", action="store_true")
    args = parser.parse_args()

    link = pylink.JLink()
    if args.serial:
        link.open(serial_no=int(args.serial, 0))
    else:
        link.open()
    try:
        link.set_tif(pylink.enums.JLinkInterfaces.SWD)
        link.set_speed(100)
        link.coresight_configure()
        if args.delay:
            time.sleep(1.0)

        show("DPIDR", lambda: link.coresight_read(0, ap=False))
        print(
            "CTRL/STAT write status",
            link.coresight_write(1, 0x5000_0000, ap=False),
        )
        show("CTRL/STAT", lambda: link.coresight_read(1, ap=False))

        print(
            "SELECT AP0 write status",
            link.coresight_write(2, 0x0000_00F0, ap=False),
        )
        show("SELECT after AP0 write", lambda: link.coresight_read(2, ap=False))
        data = ctypes.c_uint32()
        result = link._dll.JLINKARM_CORESIGHT_ReadAPDPReg(  # pylint: disable=protected-access
            3, 1, ctypes.byref(data)
        )
        print(f"AP0 IDR raw API: result={result} data=0x{data.value:08X}")
        show("AP0 IDR", lambda: link.coresight_read(3, ap=True))
        show("RDBUFF after AP0 IDR", lambda: link.coresight_read(3, ap=False))
        for repeat in range(4):
            show(
                f"AP0 IDR repeat {repeat}",
                lambda: link.coresight_read(3, ap=True),
            )
        show("AP0 BASE", lambda: link.coresight_read(2, ap=True))
        show("AP0 CFG", lambda: link.coresight_read(1, ap=True))

        print(
            "SELECT AP0 bank0 write status",
            link.coresight_write(2, 0x0000_0000, ap=False),
        )
        show("AP0 CSW", lambda: link.coresight_read(0, ap=True))
        show("AP0 TAR", lambda: link.coresight_read(1, ap=True))

        print(
            "SELECT AP1 write status",
            link.coresight_write(2, 0x0100_00F0, ap=False),
        )
        show("SELECT after AP1 write", lambda: link.coresight_read(2, ap=False))
        show("AP1 IDR", lambda: link.coresight_read(3, ap=True))
    finally:
        link.close()


if __name__ == "__main__":
    main()
