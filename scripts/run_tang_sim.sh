#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

iverilog="$repo_root/runtime/usr/bin/iverilog"
vvp="$repo_root/runtime/usr/bin/vvp"
ivl_dir="$repo_root/runtime/usr/lib/x86_64-linux-gnu/ivl"
output_dir="$repo_root/sim/out"
top="tb_tang_m3_soc_thumb2_uart"
memory_image="${MEMFILE:-$repo_root/synth/tang-20k/impl/firmware_bytes.hex}"

mkdir -p "$output_dir"
mapfile -t rtl_sources < <(find rtl -type f -name '*.v' | sort)

"$iverilog" -B "$ivl_dir/" -g2005 -Wall -I rtl -I sim \
    -s "$top" -o "$output_dir/$top.vvp" \
    "${rtl_sources[@]}" \
    sim/m3_axi_shared_memory_model.v \
    sim/m3_apb_test_reg.v \
    "sim/$top.v"

"$vvp" "$output_dir/$top.vvp" \
    +MEMFILE="$memory_image" \
    "$@"
