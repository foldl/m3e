#!/usr/bin/env python3
"""Convert a little-endian firmware binary to M3E simulation images."""

from __future__ import annotations

import argparse
from pathlib import Path


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("binary", type=Path)
    parser.add_argument("word_hex", type=Path)
    parser.add_argument("byte_hex", type=Path)
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    data = args.binary.read_bytes()
    if not data:
        raise SystemExit("firmware binary is empty")

    padded = data + bytes((-len(data)) % 4)
    args.word_hex.parent.mkdir(parents=True, exist_ok=True)
    args.byte_hex.parent.mkdir(parents=True, exist_ok=True)

    words = []
    for offset in range(0, len(padded), 4):
        word = int.from_bytes(padded[offset : offset + 4], "little")
        words.append(f"{word:08X}\n")
    with args.word_hex.open("w", encoding="ascii", newline="\n") as output:
        output.write("".join(words))

    bytes_text = "".join(f"{value:02X}\n" for value in data)
    with args.byte_hex.open("w", encoding="ascii", newline="\n") as output:
        output.write(bytes_text)


if __name__ == "__main__":
    main()
