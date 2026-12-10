#!/usr/bin/env python3
"""Print SWDIO values sampled on SWCLK rising edges from a VCD capture."""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from pathlib import Path


@dataclass
class Sample:
    time: int
    value: int
    extra: str = ""


def parse_vcd(
    path: Path,
    clock_channel: str,
    data_channel: str,
    extra_channels: list[str] | None = None,
) -> list[Sample]:
    symbols: dict[str, str] = {}
    state: dict[str, str] = {}
    samples: list[Sample] = []
    time = 0
    extra_channels = extra_channels or []

    for line in path.read_text(encoding="utf-8").splitlines():
        stripped = line.strip()
        if stripped.startswith("$var wire 1 "):
            fields = stripped.split()
            symbols[fields[3]] = fields[4]
            state[fields[3]] = "x"
            continue

        fields = stripped.split()
        if stripped.startswith("#"):
            time = int(fields[0][1:])
            fields = fields[1:]

        for token in fields:
            if len(token) < 2 or token[0] not in "01xz":
                continue
            symbol = token[1:]
            channel = symbols.get(symbol)
            if channel is None:
                continue
            old_value = state.get(symbol)
            state[symbol] = token[0]
            if channel == clock_channel and old_value != "1" and token[0] == "1":
                data_symbol = next(
                    (key for key, name in symbols.items() if name == data_channel),
                    None,
                )
                if data_symbol is not None:
                    data_value = state.get(data_symbol)
                    extra_symbols = [
                        next(
                            (
                                key
                                for key, name in symbols.items()
                                if name == channel
                            ),
                            None,
                        )
                        for channel in extra_channels
                    ]
                    extra = "".join(
                        state.get(symbol, "x") if symbol is not None else "x"
                        for symbol in extra_symbols
                    )
                    samples.append(
                        Sample(
                            time,
                            int(data_value) if data_value in "01" else -1,
                            extra,
                        )
                    )

    return samples


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("vcd", type=Path)
    parser.add_argument("--clock", default="D0")
    parser.add_argument("--data", default="D4")
    parser.add_argument("--limit", type=int, default=500)
    parser.add_argument("--start", type=int)
    parser.add_argument("--end", type=int)
    parser.add_argument("--frames", action="store_true")
    parser.add_argument("--extra", default="")
    args = parser.parse_args()

    extra_channels = [value for value in args.extra.split(",") if value]
    samples = parse_vcd(args.vcd, args.clock, args.data, extra_channels)
    print(f"samples={len(samples)}")

    if args.frames:
        index = 0
        frame_number = 0
        while index + 8 <= len(samples):
            if all(sample.value == 1 for sample in samples[index : index + 50]):
                index += 50
                continue

            frame = [sample.value for sample in samples[index : index + 8]]
            parity = sum(frame[1:5]) & 1
            valid = (
                frame[0] == 1
                and frame[6] == 0
                and frame[7] == 1
                and frame[5] == parity
            )
            if valid:
                following = [sample.value for sample in samples[index + 8 : index + 18]]
                frame_number += 1
                print(
                    f"frame={frame_number:3d} time={samples[index].time:12d} "
                    f"request={''.join(map(str, frame))} "
                    f"ap={frame[1]} rnw={frame[2]} "
                    f"addr={frame[4]}{frame[3]} "
                    f"after={' '.join(map(str, following))}"
                )
                index += 8
            else:
                index += 1
        return

    if args.start is not None or args.end is not None:
        start = args.start if args.start is not None else 0
        end = args.end if args.end is not None else 2**63 - 1
        for index, sample in enumerate(samples):
            if start <= sample.time <= end:
                print(
                    f"{index:6d} {sample.time:12d} {sample.value} "
                    f"{sample.extra}"
                )
        return

    runs: list[tuple[int, int, int, int]] = []
    for sample in samples:
        if runs and runs[-1][2] == sample.value:
            start, _, value, count = runs[-1]
            runs[-1] = (start, sample.time, value, count + 1)
        else:
            runs.append((sample.time, sample.time, sample.value, 1))

    for start, end, value, count in runs[: args.limit]:
        print(f"{start:12d} {end:12d} {count:4d} {value}")


if __name__ == "__main__":
    main()
