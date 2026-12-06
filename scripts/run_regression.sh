#!/usr/bin/env bash
set -u

# Full M3E-1 regression for the WSL/Linux Icarus Verilog environment.
# Run from any directory; paths are resolved relative to this script.

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

output_dir="${TMPDIR:-/tmp}/m3_regression"
mkdir -p "$output_dir"

rtl_sources=(
    rtl/*.v
    rtl/core/*.v
    rtl/subsystem/*.v
)

tests=(
    tb_m3_decoder
    tb_m3_alu
    tb_m3_multiplier
    tb_m3_divider
    tb_m3_regfile
    tb_m3_psr
    tb_m3_it_state
    tb_m3_address_unit
    tb_m3_fetch_unit
    tb_m3_bus_controller
    tb_m3_nvic
    tb_m3_systick
    tb_m3_scb
    tb_m3_exception_arbiter
    tb_m3_scs
    tb_root_basic
    tb_root_exception
    tb_root_irq
    tb_root_hardfault
    tb_root_call_stack
    tb_root_it
    tb_root_memory
    tb_root_thum2_memory
    tb_root_dual
    tb_root_exclusive
    tb_root_systick
    tb_root_exception_ldr
    tb_m3_irq
    tb_cortex_m3_core
)

failures=0

for top in "${tests[@]}"; do
    test_file="sim/${top}.v"
    if [[ ! -f "$test_file" ]]; then
        echo "SKIP: $top (missing $test_file)"
        continue
    fi

    echo "RUN: $top"
    compile_log="$output_dir/${top}.compile.log"
    if ! iverilog -g2005 -Wall -I rtl -I sim -s "$top" \
        -o "$output_dir/${top}.vvp" \
        "${rtl_sources[@]}" sim/m3_memory_model.v "$test_file" \
        2>"$compile_log"; then
        echo "FAIL: $top compile"
        cat "$compile_log"
        failures=$((failures + 1))
        continue
    fi
    if [[ -s "$compile_log" ]]; then
        cat "$compile_log"
    fi

    case "$top" in
        tb_cortex_m3_core)
            run_args=(
                "+MEMFILE=scripts/smoke.hex"
                "+EXPECT_FETCH_ADDR=8"
                "+MAX_CYCLES=2000"
                "+FAIL_ON_LOCKUP=1"
            )
            ;;
        *)
            run_args=()
            ;;
    esac

    run_log="$output_dir/${top}.run.log"
    if [[ ${#run_args[@]} -gt 0 ]]; then
        vvp "$output_dir/${top}.vvp" "${run_args[@]}" >"$run_log" 2>&1
    else
        vvp "$output_dir/${top}.vvp" >"$run_log" 2>&1
    fi
    run_status=$?
    cat "$run_log"
    if [[ "$run_status" -ne 0 ]] || ! grep -q "PASS:" "$run_log"; then
        failures=$((failures + 1))
    fi
done

if [[ "$failures" -ne 0 ]]; then
    echo "REGRESSION_FAILED: $failures test(s)"
    exit 1
fi

echo "REGRESSION_PASSED"
