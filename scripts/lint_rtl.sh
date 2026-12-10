#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

if ! command -v iverilog >/dev/null 2>&1; then
    echo "ERROR: iverilog is not installed or not on PATH." >&2
    exit 2
fi

mapfile -t rtl_files < <(find rtl -type f -name '*.v' | sort)
if [ "${#rtl_files[@]}" -eq 0 ]; then
    echo "ERROR: no Verilog RTL files found." >&2
    exit 2
fi

ivl_dir="$repo_root/runtime/usr/lib/x86_64-linux-gnu/ivl"

iverilog -B "$ivl_dir/" -g2005 -Wall -I rtl -t null "${rtl_files[@]}"
echo "PASS: Icarus Verilog syntax/elaboration check"

# Elaborate each integration top explicitly.  Without -s, Icarus also treats
# every otherwise-uninstantiated module as a root, which can hide a top-level
# integration error behind a successful standalone-module elaboration.
iverilog -B "$ivl_dir/" -g2005 -Wall -I rtl -s cortex_m3_core -t null "${rtl_files[@]}"
echo "PASS: Icarus Verilog cortex_m3_core elaboration check"

iverilog -B "$ivl_dir/" -g2005 -Wall -I rtl -s cortex_m3_soc -t null "${rtl_files[@]}"
echo "PASS: Icarus Verilog cortex_m3_soc elaboration check"

