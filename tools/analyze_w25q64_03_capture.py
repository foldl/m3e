#!/usr/bin/env python3
"""Decode W25Q64 03h single-lane frames for QSPI harness verification."""

from __future__ import annotations

import argparse
import pathlib

import numpy as np

from analyze_w25q64_3b_capture import (
    CHANNEL_ROLES,
    bits_to_int,
    collect_frames,
    load_capture,
)


EXPECTED_CLOCKS = 8 + 24 + 16 * 8


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("capture", type=pathlib.Path)
    parser.add_argument("--image", required=True, type=pathlib.Path)
    parser.add_argument("--output", type=pathlib.Path)
    args = parser.parse_args()

    samples, rate, probes, _ = load_capture(args.capture)
    bits = {role: probes[channel] for role, channel in CHANNEL_ROLES.items()}
    io0 = (samples >> bits["IO0"]) & 1
    sck = (samples >> bits["SCK"]) & 1
    io1 = (samples >> bits["IO1"]) & 1
    cs = (samples >> bits["CS_N"]) & 1
    image = args.image.read_bytes()

    sources = []
    for fall, end, clocks in collect_frames(samples, bits):
        if len(clocks) >= 8 and bits_to_int(io0[clocks[:8]]) == 0x03:
            sources.append((clocks, "cs_frame"))

    cs_edges = int(np.count_nonzero(cs[1:] != cs[:-1]))
    fallback = False
    if not sources:
        rising = np.flatnonzero((sck[:-1] == 0) & (sck[1:] == 1)) + 1
        if len(rising):
            gap_threshold = max(128, rate // 20000)
            for clocks in np.split(
                rising, np.flatnonzero(np.diff(rising) > gap_threshold) + 1
            ):
                if len(clocks) >= EXPECTED_CLOCKS and bits_to_int(
                    io0[clocks[:8]]
                ) == 0x03:
                    sources.append((clocks, "sck_burst"))
                    fallback = True

    frames = []
    for clocks, source in sources:
        address = bits_to_int(io0[clocks[8:32]])
        payload = bytes(
            bits_to_int(io1[clocks[32 + index * 8 : 40 + index * 8]])
            for index in range(16)
        )
        expected = image[address : address + 16]
        expected += b"\xFF" * (16 - len(expected))
        frames.append(
            {
                "source": source,
                "clocks": int(len(clocks)),
                "address": f"0x{address:06X}",
                "data": payload.hex().upper(),
                "expected": expected.hex().upper(),
                "match": payload == expected,
                "io1_transitions": int(
                    np.count_nonzero(
                        io1[clocks[32:]] != io1[clocks[31:-1]]
                    )
                ),
            }
        )

    complete = [frame for frame in frames if frame["clocks"] == EXPECTED_CLOCKS]
    cs_ok = bool(complete) and not fallback
    io1_active = any(frame["io1_transitions"] > 0 for frame in complete)
    matching_frames = [frame for frame in complete if frame["match"]]
    data_ok = bool(matching_frames)
    passed = cs_ok and io1_active and data_ok

    lines = [
        "W25Q64 03H SINGLE-LANE HARNESS AUDIT",
        f"capture={args.capture.resolve()}",
        f"samplerate_hz={rate}",
        f"cs_edges={cs_edges}",
        f"cs_levels={sorted(set(cs.tolist()))}",
        f"cs_framing_verified={'PASS' if cs_ok else 'FAIL'}",
        f"sck_burst_fallback={fallback}",
        f"complete_03_frames={len(complete)}",
        f"matching_03_frames={len(matching_frames)}",
        f"io1_toggles_in_data={io1_active}",
        f"matching_data_verified={data_ok}",
    ]
    for index, frame in enumerate(frames):
        lines.append(
            f"frame[{index}] clocks={frame['clocks']} "
            f"address={frame['address']} data={frame['data']} "
            f"expected={frame['expected']} "
            f"io1_toggles={frame['io1_transitions']} "
            f"match={'PASS' if frame['match'] else 'FAIL'}"
        )
    lines.append(f"HARNESS_03_VERIFIED={'PASS' if passed else 'FAIL'}")
    report = "\n".join(lines) + "\n"
    if args.output:
        args.output.write_text(report, encoding="ascii")
    print(report, end="")
    return 0 if passed else 2


if __name__ == "__main__":
    raise SystemExit(main())
