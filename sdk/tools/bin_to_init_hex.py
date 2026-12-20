#!/usr/bin/env python3
"""Convert a binary image to a fixed-size, little-endian FPGA memory init file."""

from __future__ import annotations

import argparse
from pathlib import Path


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("binary", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--words", type=int, default=1024)
    parser.add_argument("--fill", type=lambda value: int(value, 0), default=0)
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    data = args.binary.read_bytes()
    if not data:
        raise SystemExit("input binary is empty")
    if len(data) > args.words * 4:
        raise SystemExit(
            f"input binary is {len(data)} bytes; memory capacity is "
            f"{args.words * 4} bytes"
        )

    padded = data + bytes((-len(data)) % 4)
    words = [
        int.from_bytes(padded[offset : offset + 4], "little")
        for offset in range(0, len(padded), 4)
    ]
    fill = args.fill & 0xFFFF_FFFF
    words.extend([fill] * (args.words - len(words)))

    args.output.parent.mkdir(parents=True, exist_ok=True)
    with args.output.open("w", encoding="ascii", newline="\n") as output:
        output.write("".join(f"{word:08X}\n" for word in words))


if __name__ == "__main__":
    main()
