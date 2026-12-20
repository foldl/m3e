#!/usr/bin/env python3
"""Decode and audit W25Q64 3Bh Dual Output frames from an SLogic .sr capture."""

from __future__ import annotations

import argparse
import configparser
import hashlib
import json
import pathlib
import re
import sys
import zipfile

import numpy as np


EXPECTED_CLOCKS = 8 + 24 + 8 + 16 * 4
CHANNEL_ROLES = {
    "IO0": "D1",
    "SCK": "D2",
    "IO3": "D3",
    "IO2": "D5",
    "IO1": "D6",
    "CS_N": "D7",
}


def parse_rate(value: str) -> int:
    match = re.fullmatch(r"\s*([0-9]+(?:\.[0-9]+)?)\s*([kKmMgG]?)(?:Hz)?\s*", value)
    if not match:
        raise ValueError(f"unsupported samplerate {value!r}")
    prefix = {"": 1, "k": 1_000, "m": 1_000_000, "g": 1_000_000_000}
    return int(round(float(match.group(1)) * prefix[match.group(2).lower()]))


def load_capture(path: pathlib.Path):
    with zipfile.ZipFile(path) as archive:
        metadata_text = archive.read("metadata").decode("utf-8", errors="replace")
        logic_names = sorted(
            (name for name in archive.namelist() if name.startswith("logic-1-")),
            key=lambda name: int(name.rsplit("-", 1)[1]),
        )
        raw = b"".join(archive.read(name) for name in logic_names)

    parser = configparser.ConfigParser()
    parser.read_string(metadata_text)
    device = parser["device 1"]
    rate = parse_rate(device["samplerate"])
    probes = {
        value.strip(): int(key[5:]) - 1
        for key, value in device.items()
        if key.startswith("probe")
    }
    unitsize_match = re.search(r"^unitsize=(\d+)\s*$", metadata_text, re.MULTILINE)
    if not unitsize_match:
        raise RuntimeError("capture metadata has no unitsize")
    dtype = {1: "<u1", 2: "<u2", 4: "<u4"}[int(unitsize_match.group(1))]
    return np.frombuffer(raw, dtype=dtype), rate, probes, metadata_text


def bits_to_int(bits: np.ndarray) -> int:
    value = 0
    for bit in bits:
        value = (value << 1) | int(bit)
    return value


def collect_frames(samples: np.ndarray, bits: dict[str, int]):
    cs = (samples >> bits["CS_N"]) & 1
    sck = (samples >> bits["SCK"]) & 1
    falls = np.flatnonzero((cs[:-1] == 1) & (cs[1:] == 0)) + 1
    rises = np.flatnonzero((cs[:-1] == 0) & (cs[1:] == 1)) + 1
    for fall in falls:
        index = np.searchsorted(rises, fall, side="right")
        if index == len(rises):
            continue
        end = int(rises[index])
        clocks = (
            np.flatnonzero(
                (sck[fall : end - 1] == 0) & (sck[fall + 1 : end] == 1)
            )
            + fall
            + 1
        )
        yield int(fall), end, clocks


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("capture", type=pathlib.Path)
    parser.add_argument("--image", type=pathlib.Path)
    parser.add_argument("--output", type=pathlib.Path)
    arguments = parser.parse_args()

    samples, rate, probes, _ = load_capture(arguments.capture)
    missing = [channel for channel in CHANNEL_ROLES.values() if channel not in probes]
    if missing:
        raise SystemExit(f"capture is missing channels {missing}")
    bit_positions = {
        role: probes[channel] for role, channel in CHANNEL_ROLES.items()
    }
    io0 = (samples >> bit_positions["IO0"]) & 1
    io1 = (samples >> bit_positions["IO1"]) & 1
    io2 = (samples >> bit_positions["IO2"]) & 1
    io3 = (samples >> bit_positions["IO3"]) & 1
    image = arguments.image.read_bytes() if arguments.image else None

    cs_bit = bit_positions["CS_N"]
    sck_bit = bit_positions["SCK"]
    cs = (samples >> cs_bit) & 1
    sck = (samples >> sck_bit) & 1
    cs_edges = int(np.count_nonzero(cs[1:] != cs[:-1]))
    cs_frames = list(collect_frames(samples, bit_positions))

    frame_sources = []
    for fall, end, clocks in cs_frames:
        if len(clocks) < 8:
            continue
        opcode = bits_to_int(io0[clocks[:8]])
        if opcode == 0x3B:
            frame_sources.append((fall, end, clocks, "cs_frame"))

    sck_burst_fallback = False
    if not frame_sources:
        # During pin bring-up CS_n may be absent from the analyzer harness.
        # SCLK bursts still separate the standalone test's requests, so report
        # command framing while keeping CS and dual-output verification failed.
        rising = np.flatnonzero((sck[:-1] == 0) & (sck[1:] == 1)) + 1
        if len(rising):
            gap_threshold = max(128, rate // 1000)
            groups = np.split(rising, np.flatnonzero(np.diff(rising) > gap_threshold) + 1)
            for clocks in groups:
                if len(clocks) < 8:
                    continue
                if bits_to_int(io0[clocks[:8]]) == 0x3B:
                    frame_sources.append(
                        (int(clocks[0]), int(clocks[-1]), clocks, "sck_burst")
                    )
                    sck_burst_fallback = True

    frames = []
    for fall, end, clocks, source in frame_sources:
        record = {
            "start_sample": fall,
            "end_sample": end,
            "clock_count": int(len(clocks)),
            "opcode": "3B",
            "frame_source": source,
            "complete": len(clocks) == EXPECTED_CLOCKS,
        }
        if len(clocks) < EXPECTED_CLOCKS:
            frames.append(record)
            continue

        address = bits_to_int(io0[clocks[8:32]])
        payload = bytearray()
        io0_bits: list[int] = []
        io1_bits: list[int] = []
        for offset in range(40, EXPECTED_CLOCKS, 4):
            value = 0
            for pair in range(4):
                clock = clocks[offset + pair]
                bit_odd = int(io1[clock])
                bit_even = int(io0[clock])
                io1_bits.append(bit_odd)
                io0_bits.append(bit_even)
                value = (value << 2) | (bit_odd << 1) | bit_even
            payload.append(value)

        record.update(
            {
                "address": f"0x{address:06X}",
                "dummy_clocks": 8,
                "data_clocks": 64,
                "data": bytes(payload).hex().upper(),
                "io0_data_transitions": sum(
                    left != right
                    for left, right in zip(io0_bits, io0_bits[1:])
                ),
                "io1_data_transitions": sum(
                    left != right
                    for left, right in zip(io1_bits, io1_bits[1:])
                ),
                "io2_levels_during_data": sorted(
                    set(io2[clocks[40:EXPECTED_CLOCKS]].tolist())
                ),
                "io3_levels_during_data": sorted(
                    set(io3[clocks[40:EXPECTED_CLOCKS]].tolist())
                ),
            }
        )
        if image is not None:
            expected = image[address : address + 16]
            expected += b"\xFF" * (16 - len(expected))
            record["expected"] = expected.hex().upper()
            record["data_matches_image"] = bytes(payload) == expected
        frames.append(record)

    complete = [frame for frame in frames if frame["complete"]]
    all_frames_complete = bool(frames) and len(complete) == len(frames)
    cs_framing_verified = all_frames_complete and not sck_burst_fallback
    lanes_engaged = any(
        frame["io0_data_transitions"] > 0
        and frame["io1_data_transitions"] > 0
        for frame in complete
    )
    dual_engaged = cs_framing_verified and lanes_engaged and all(
        frame["clock_count"] == EXPECTED_CLOCKS
        and frame["io2_levels_during_data"] == [1]
        and frame["io3_levels_during_data"] == [1]
        and frame.get("data_matches_image", True)
        for frame in complete
    )
    result = {
        "capture": str(arguments.capture.resolve()),
        "capture_sha256": hashlib.sha256(arguments.capture.read_bytes()).hexdigest(),
        "samplerate_hz": rate,
        "channel_roles": CHANNEL_ROLES,
        "expected_clocks_per_16_byte_frame": EXPECTED_CLOCKS,
        "frames_3b": len(frames),
        "complete_frames": len(complete),
        "cs_edges": cs_edges,
        "cs_levels": sorted(set(cs.tolist())),
        "cs_framing_verified": cs_framing_verified,
        "sck_burst_fallback": sck_burst_fallback,
        "dual_output_verified": dual_engaged,
        "frames": frames,
    }

    lines = [
        "W25Q64 3BH DUAL-OUTPUT LOGIC-ANALYZER AUDIT",
        f"capture={result['capture']}",
        f"capture_sha256={result['capture_sha256']}",
        f"samplerate_hz={rate}",
        "channel_roles="
        + " ".join(f"{role}={channel}" for role, channel in CHANNEL_ROLES.items()),
        f"frames_3b={len(frames)}",
        f"complete_frames={len(complete)}",
        f"cs_edges={cs_edges}",
        f"cs_levels={result['cs_levels']}",
        f"cs_framing_verified={'PASS' if cs_framing_verified else 'FAIL'}",
        f"sck_burst_fallback={sck_burst_fallback}",
    ]
    for index, frame in enumerate(frames):
        line = (
            f"frame[{index}] complete={frame['complete']} "
            f"clocks={frame['clock_count']}"
        )
        if "address" in frame:
            line += (
                f" address={frame['address']} data={frame['data']}"
                f" source={frame['frame_source']}"
                f" io0_toggles={frame['io0_data_transitions']}"
                f" io1_toggles={frame['io1_data_transitions']}"
                f" io2={frame['io2_levels_during_data']}"
                f" io3={frame['io3_levels_during_data']}"
            )
            if "expected" in frame:
                line += f" image_match={frame['data_matches_image']}"
        lines.append(line)
    lines.append(
        "DUAL_OUTPUT_VERIFIED="
        + ("PASS" if dual_engaged else "FAIL")
    )
    report = "\n".join(lines) + "\n"
    if arguments.output:
        arguments.output.parent.mkdir(parents=True, exist_ok=True)
        arguments.output.write_text(
            report
            + "\nJSON\n"
            + json.dumps(result, indent=2)
            + "\n",
            encoding="ascii",
        )
    print(report, end="")
    return 0 if dual_engaged else 2


if __name__ == "__main__":
    raise SystemExit(main())
