#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

if ! command -v iverilog >/dev/null 2>&1 ||
   ! command -v vvp >/dev/null 2>&1; then
    echo "ERROR: Icarus Verilog is not installed or not on PATH." >&2
    exit 2
fi

mkdir -p sim/out
mapfile -t rtl_files < <(find rtl -type f -name '*.v' | sort)

iverilog -g2005 -Wall -I rtl -I sim -s tb_cortex_m3_core \
    -o sim/out/tb_cortex_m3_core.vvp \
    "${rtl_files[@]}" \
    sim/m3_memory_model.v \
    sim/tb_cortex_m3_core.v
vvp sim/out/tb_cortex_m3_core.vvp \
    "+MEMFILE=$repo_root/scripts/smoke.hex" \
    "+EXPECT_FETCH_ADDR=8" \
    "+MAX_CYCLES=2000" \
    "+FAIL_ON_LOCKUP=1" \
    "+TEST_SYSRESET=1"
