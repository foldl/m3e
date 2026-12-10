#!/usr/bin/env python3
"""Read only AP0 IDR through J-Link after a delay for logic capture."""

from __future__ import annotations

import time

import pylink


def main() -> None:
    link = pylink.JLink()
    link.open(serial_no=180100254)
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
