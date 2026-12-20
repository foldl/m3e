#!/usr/bin/env bash
set -u

# Full M3E-1/M3E-2 regression for the WSL/Linux Icarus Verilog environment.
# Run from any directory; paths are resolved relative to this script.

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

output_dir="${TMPDIR:-/tmp}/m3_regression"
ivl_dir="$repo_root/runtime/usr/lib/x86_64-linux-gnu/ivl"
mkdir -p "$output_dir"

mapfile -t rtl_sources < <(find rtl -type f -name '*.v' | sort)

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
    tb_m3_debug_unit
    tb_m3_instruction_cache
    tb_m3_flash_cacheability_gate
    tb_m3_icache_flash_window
    tb_m3_data_cache
    tb_m3_mpu
    tb_m3_axi4lite_master
    tb_m3_apb_bridge
    tb_m3_axi4_burst_master
    tb_m3_apb_burst_adapter
    tb_m3_axi4_register_slave
    tb_m3_ahb_lite_bus
    tb_m3_apb_to_ahb_lite
    tb_m3_ahb_peripherals
    tb_m3_uart
    tb_m3_qspi
    tb_m3_w25q64_ahb
    tb_m3_gpio
    tb_m3_fpb
    tb_m3_dwt
    tb_m3_trace_unit
    tb_m3_system_debug
    tb_m3_swj_dp
    tb_m3_swd_sync
    tb_m3_swd_request
    tb_m3_debug_rom
    tb_root_basic
    tb_root_exception
    tb_root_irq
    tb_root_hardfault
    tb_root_call_stack
    tb_root_it
    tb_root_memory
    tb_subword_audit
    tb_byte_reg
    tb_root_thum2_memory
    tb_root_dual
    tb_root_exclusive
    tb_root_systick
    tb_root_exception_ldr
    tb_root_debug
    tb_m3_core_debug
    tb_root_mpu
    tb_root_memmanage
    tb_root_mpu_precision
    tb_root_mpu_instr
    tb_m3_soc
    tb_m3_soc_wb_sram
    tb_m3_soc_mpu_fault
    tb_m3_soc_coherence
    tb_m3_soc_cpu_peripherals
    tb_m3_irq
    tb_cortex_m3_core
    tb_m3_boot_flash
)

# Optional arguments select a subset of top-level tests.
if [[ $# -gt 0 ]]; then
    tests=("$@")
fi

failures=0

for top in "${tests[@]}"; do
    case "$top" in
        tb_root_debug)
            test_file="sim/debug/tb_root_debug.v"
            ;;
        *)
            test_file="$(find sim -type f -name "${top}.v" -print -quit)"
            ;;
    esac
    if [[ ! -f "$test_file" ]]; then
        echo "FAIL: $top (missing $test_file)"
        failures=$((failures + 1))
        continue
    fi

    echo "RUN: $top"
    compile_log="$output_dir/${top}.compile.log"
    if ! iverilog -B "$ivl_dir/" -g2005 -Wall -I rtl -I sim -I sim/debug -s "$top" \
        -o "$output_dir/${top}.vvp" \
        "${rtl_sources[@]}" sim/m3_memory_model.v \
        sim/m3_axi_memory_model.v sim/m3_axi_shared_memory_model.v \
        sim/m3_axi4_burst_memory_model.v sim/debug/m3_dap_apb_memory.v \
        sim/m3_apb_test_reg.v "$test_file" \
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
                "+TEST_SYSRESET=1"
            )
            ;;
        tb_m3_soc)
            run_args=(
                "+MEMFILE=tests/soc_cache_axi_apb.hex"
            )
            ;;
        tb_m3_soc_mpu_fault)
            run_args=(
                "+MEMFILE=tests/mpu_fault.hex"
            )
            ;;
        tb_m3_soc_coherence)
            run_args=(
                "+MEMFILE=tests/soc_cache_coherence.hex"
            )
            ;;
        tb_m3_soc_cpu_peripherals)
            run_args=(
                "+MEMFILE=tests/soc_peripherals.hex"
            )
            ;;
        *)
            run_args=()
            ;;
    esac

    run_log="$output_dir/${top}.run.log"
    if [[ ${#run_args[@]} -gt 0 ]]; then
        vvp -M"$ivl_dir" "$output_dir/${top}.vvp" "${run_args[@]}" >"$run_log" 2>&1
    else
        vvp -M"$ivl_dir" "$output_dir/${top}.vvp" >"$run_log" 2>&1
    fi
    run_status=$?
    cat "$run_log"
    if [[ "$run_status" -ne 0 ]] ||
       ! grep -q "PASS:" "$run_log" ||
       grep -q "FAIL:" "$run_log"; then
        failures=$((failures + 1))
    fi
done

if [[ "$failures" -ne 0 ]]; then
    echo "REGRESSION_FAILED: $failures test(s)"
    exit 1
fi

echo "REGRESSION_PASSED"
