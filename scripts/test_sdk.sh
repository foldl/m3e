#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

if [[ -z "${CMSIS_DIR:-}" ]]; then
    echo "ERROR: set CMSIS_DIR to the CMSIS Include directory." >&2
    exit 2
fi

build_dir="$repo_root/build/tang20k_sdk_test"
firmware_hex="$repo_root/synth/tang-20k/src/firmware.hex"
firmware_bytes_hex="$repo_root/synth/tang-20k/impl/firmware_bytes.hex"

make -C sdk clean \
    "CMSIS_DIR=$CMSIS_DIR" \
    "BUILD_DIR=$build_dir"

make -C sdk \
    "CMSIS_DIR=$CMSIS_DIR" \
    "BUILD_DIR=$build_dir" \
    "SYSCLK_HZ=27000000UL" \
    "FIRMWARE_HEX=$firmware_hex" \
    "FIRMWARE_BYTES_HEX=$firmware_bytes_hex"

MEMFILE="$firmware_bytes_hex" bash scripts/run_tang_sim.sh
