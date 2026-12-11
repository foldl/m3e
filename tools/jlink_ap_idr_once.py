#!/usr/bin/env python3
"""Read only AP0 IDR through J-Link after a delay for logic capture."""

from __future__ import annotations

import argparse
import os
import time

import pylink


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--serial",
        default=os.environ.get("JLINK_SERIAL"),
        help="J-Link serial number; defaults to JLINK_SERIAL or probe auto-selection",
    )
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
        time.sleep(1.0)

        print("DPIDR", hex(link.coresight_read(0, ap=False)))
        link.coresight_write(1, 0x5000_0000, ap=False)
        print("CTRL/STAT", hex(link.coresight_read(1, ap=False)))
        link.coresight_write(2, 0x0000_00F0, ap=False)
        print("SELECT", hex(link.coresight_read(2, ap=False)))
        print("AP0 IDR", hex(link.coresight_read(3, ap=True)))
    finally:
        link.close()


if __name__ == "__main__":
    main()
