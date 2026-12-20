#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

if ! command -v iverilog >/dev/null 2>&1; then
    echo "ERROR: iverilog is not installed or not on PATH." >&2
    echo "Install it with: sudo apt-get install iverilog" >&2
    exit 2
fi
if ! command -v vvp >/dev/null 2>&1; then
    echo "ERROR: vvp is not installed or not on PATH." >&2
    exit 2
fi

out_dir="${TMPDIR:-/tmp}/m3e_unit_tests"
ivl_dir="$repo_root/runtime/usr/lib/x86_64-linux-gnu/ivl"
mkdir -p "$out_dir"

run_test() {
    local top="$1"
    shift
    local output="$out_dir/$top.vvp"

    echo "== $top =="
    iverilog -B "$ivl_dir/" -g2005 -Wall -I rtl -I sim/debug -s "$top" -o "$output" "$@"
    if ! vvp -M"$ivl_dir" "$output" | tee "$out_dir/$top.log"; then
        echo "FAIL: $top simulator exited unsuccessfully" >&2
        exit 1
    fi
    if ! grep -q "PASS:" "$out_dir/$top.log" ||
       grep -q "FAIL:" "$out_dir/$top.log"; then
        echo "FAIL: $top did not report a clean PASS" >&2
        exit 1
    fi
}

run_test tb_m3_regfile \
    sim/tb_m3_regfile.v rtl/core/m3_regfile.v
run_test tb_m3_psr \
    sim/tb_m3_psr.v rtl/core/m3_psr.v
run_test tb_m3_it_state \
    sim/tb_m3_it_state.v rtl/core/m3_it_state.v
run_test tb_m3_address_unit \
    sim/tb_m3_address_unit.v rtl/core/m3_address_unit.v
run_test tb_m3_fetch_unit \
    sim/tb_m3_fetch_unit.v rtl/core/m3_fetch_unit.v
run_test tb_m3_bus_controller \
    sim/tb_m3_bus_controller.v rtl/core/m3_bus_controller.v
run_test tb_m3_decoder \
    sim/tb_m3_decoder.v rtl/core/m3_decoder.v
run_test tb_m3_alu \
    sim/tb_m3_alu.v rtl/core/m3_alu.v
run_test tb_m3_multiplier \
    sim/tb_m3_multiplier.v rtl/core/m3_multiplier.v
run_test tb_m3_divider \
    sim/tb_m3_divider.v rtl/core/m3_divider.v
run_test tb_m3_nvic \
    sim/tb_m3_nvic.v rtl/subsystem/m3_nvic.v
run_test tb_m3_systick \
    sim/tb_m3_systick.v rtl/subsystem/m3_systick.v
run_test tb_m3_scb \
    sim/tb_m3_scb.v rtl/subsystem/m3_scb.v
run_test tb_m3_exception_arbiter \
    sim/tb_m3_exception_arbiter.v rtl/subsystem/m3_exception_arbiter.v
run_test tb_m3_scs \
    sim/tb_m3_scs.v rtl/subsystem/m3_scs.v \
    rtl/subsystem/m3_nvic.v rtl/subsystem/m3_systick.v
run_test tb_m3_debug_unit \
    sim/debug/tb_m3_debug_unit.v rtl/debug/m3_debug_unit.v
run_test tb_m3_instruction_cache \
    sim/cache/tb_m3_instruction_cache.v rtl/cache/m3_instruction_cache.v
run_test tb_m3_flash_cacheability_gate \
    sim/cache/tb_m3_flash_cacheability_gate.v \
    rtl/cache/m3_flash_cacheability_gate.v
run_test tb_m3_icache_flash_window \
    sim/cache/tb_m3_icache_flash_window.v \
    rtl/cache/m3_instruction_cache.v rtl/bus/m3_ahb_lite_burst_master.v
run_test tb_m3_data_cache \
    sim/cache/tb_m3_data_cache.v rtl/cache/m3_data_cache.v
run_test tb_m3_mpu \
    sim/memory/tb_m3_mpu.v rtl/memory/m3_mpu.v
run_test tb_m3_axi4lite_master \
    sim/bus/tb_m3_axi4lite_master.v rtl/bus/m3_axi4lite_master.v
run_test tb_m3_apb_bridge \
    sim/bus/tb_m3_apb_bridge.v rtl/bus/m3_apb_bridge.v
run_test tb_m3_apb_burst_adapter \
    sim/bus/tb_m3_apb_burst_adapter.v rtl/bus/m3_apb_burst_adapter.v \
    rtl/bus/m3_apb_bridge.v sim/m3_apb_test_reg.v
run_test tb_m3_axi4_register_slave \
    sim/bus/tb_m3_axi4_register_slave.v \
    rtl/bus/m3_axi4_register_slave.v
run_test tb_m3_axi4_burst_master \
    sim/bus/tb_m3_axi4_burst_master.v \
    sim/m3_axi4_burst_memory_model.v \
    rtl/bus/m3_axi4_burst_master.v
run_test tb_m3_ahb_lite_bus \
    sim/bus/tb_m3_ahb_lite_bus.v \
    rtl/bus/m3_ahb_lite_burst_master.v \
    rtl/memory/m3_ahb_lite_dual_port_ram.v \
    rtl/memory/m3_ahb_ram_storage_portable.v
run_test tb_m3_apb_to_ahb_lite \
    sim/bus/tb_m3_apb_to_ahb_lite.v rtl/bus/m3_apb_to_ahb_lite.v
run_test tb_m3_fpb \
    sim/debug/tb_m3_fpb.v rtl/debug/m3_fpb.v
run_test tb_m3_dwt \
    sim/debug/tb_m3_dwt.v rtl/debug/m3_dwt.v
run_test tb_m3_trace_unit \
    sim/debug/tb_m3_trace_unit.v rtl/debug/m3_trace_unit.v
run_test tb_m3_system_debug \
    sim/debug/tb_m3_system_debug.v \
    rtl/debug/m3_system_debug.v rtl/debug/m3_dwt.v rtl/debug/m3_fpb.v
run_test tb_m3_swj_dp \
    sim/debug/tb_m3_swj_dp.v sim/debug/m3_dap_apb_memory.v \
    rtl/debug/m3_swj_dp.v rtl/debug/m3_mem_ap.v
run_test tb_m3_swd_sync \
    sim/debug/tb_m3_swd_sync.v sim/debug/m3_dap_apb_memory.v \
    rtl/debug/m3_swj_dp.v rtl/debug/m3_mem_ap.v
run_test tb_m3_swd_request \
    sim/debug/tb_m3_swd_request.v sim/debug/m3_dap_apb_memory.v \
    rtl/debug/m3_swj_dp.v rtl/debug/m3_mem_ap.v
run_test tb_m3_debug_rom \
    sim/debug/tb_m3_debug_rom.v rtl/debug/m3_debug_rom.v

run_hw_timing_test() {
    local top="$1"
    shift
    local output="$out_dir/${top}_hw_timing.vvp"

    echo "== $top (13.5 MHz / 100 kHz timing) =="
    iverilog -B "$ivl_dir/" -g2005 -Wall -DSWD_HARDWARE_TIMING \
        -I rtl -I sim/debug -s "$top" -o "$output" "$@"
    if ! vvp -M"$ivl_dir" "$output" | tee "$out_dir/${top}_hw_timing.log"; then
        echo "FAIL: $top hardware-timing simulator failed" >&2
        exit 1
    fi
    if ! grep -q "PASS:" "$out_dir/${top}_hw_timing.log" ||
       grep -q "FAIL:" "$out_dir/${top}_hw_timing.log"; then
        echo "FAIL: $top hardware-timing test did not report a clean PASS" >&2
        exit 1
    fi
}

run_hw_timing_late_test() {
    local top="$1"
    shift
    local output="$out_dir/${top}_hw_timing_late.vvp"

    echo "== $top (13.5 MHz / 100 kHz late-data timing) =="
    iverilog -B "$ivl_dir/" -g2005 -Wall -DSWD_HARDWARE_TIMING \
        -DSWD_LATE_DATA -I rtl -I sim/debug -s "$top" -o "$output" "$@"
    if ! vvp -M"$ivl_dir" "$output" \
        | tee "$out_dir/${top}_hw_timing_late.log"; then
        echo "FAIL: $top late-data hardware-timing simulator failed" >&2
        exit 1
    fi
    if ! grep -q "PASS:" "$out_dir/${top}_hw_timing_late.log" ||
       grep -q "FAIL:" "$out_dir/${top}_hw_timing_late.log"; then
        echo "FAIL: $top late-data test did not report a clean PASS" >&2
        exit 1
    fi
}

run_hw_timing_test tb_m3_swj_dp \
    sim/debug/tb_m3_swj_dp.v sim/debug/m3_dap_apb_memory.v \
    rtl/debug/m3_swj_dp.v rtl/debug/m3_mem_ap.v
run_hw_timing_test tb_m3_swd_sync \
    sim/debug/tb_m3_swd_sync.v sim/debug/m3_dap_apb_memory.v \
    rtl/debug/m3_swj_dp.v rtl/debug/m3_mem_ap.v
run_hw_timing_test tb_m3_swd_request \
    sim/debug/tb_m3_swd_request.v sim/debug/m3_dap_apb_memory.v \
    rtl/debug/m3_swj_dp.v rtl/debug/m3_mem_ap.v
run_hw_timing_late_test tb_m3_swd_sync \
    sim/debug/tb_m3_swd_sync.v sim/debug/m3_dap_apb_memory.v \
    rtl/debug/m3_swj_dp.v rtl/debug/m3_mem_ap.v

run_test tb_m3_uart \
    sim/peripherals/tb_m3_uart.v rtl/peripherals/m3_uart.v
run_test tb_m3_qspi \
    sim/peripherals/tb_m3_qspi.v rtl/peripherals/m3_qspi.v \
    rtl/bus/m3_axi4_register_slave.v
run_test tb_m3_w25q64_ahb \
    sim/peripherals/tb_m3_w25q64_ahb.v \
    rtl/peripherals/m3_w25q64_ahb.v
run_test tb_m3_gpio \
    sim/peripherals/tb_m3_gpio.v rtl/peripherals/m3_gpio.v \
    rtl/bus/m3_axi4_register_slave.v
run_test tb_m3_ahb_peripherals \
    sim/peripherals/tb_m3_ahb_peripherals.v \
    rtl/peripherals/m3_qspi.v rtl/peripherals/m3_gpio.v \
    rtl/bus/m3_ahb_lite_register_slave.v
run_test tb_m3_axi_dual_port_ram \
    sim/tb_m3_axi_dual_port_ram.v \
    rtl/memory/m3_axi_dual_port_ram.v \
    rtl/memory/m3_axi_ram_storage_portable.v

echo
echo "PASS: all available M3E unit tests"

