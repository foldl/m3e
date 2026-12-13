# M3E-4 Simulation Guide

## Toolchain

The repository is tested with Icarus Verilog 12 and `make` under
Ubuntu/WSL/Linux:

```bash
sudo apt-get update
sudo apt-get install iverilog make
```

The C SDK path additionally requires GNU Arm Embedded GCC, Python 3, and a
CMSIS `Include` directory containing `core_cm3.h`.

No FPGA toolchain is required. The ignored local `runtime/` directory is not
used by the build or test contract.

## Commands

From a Bash or WSL shell at the repository root:

```bash
make test-unit
make test-smoke
make test-regression
make test-sdk CMSIS_DIR="$CMSIS_DIR"
make test
make lint
```

The Make targets map to:

| Target | Command | Coverage |
|---|---|---|
| `test-unit` | `bash scripts/run_unit_tests.sh` | Directed leaf and subsystem benches |
| `test-smoke` | `bash scripts/run_tests.sh` | Bounded `tb_cortex_m3_core` smoke run |
| `test-regression` | `bash scripts/run_regression.sh` | Full directed integration and program list |
| `test-sdk` | `bash scripts/test_sdk.sh` | Builds C Hello World and boots it in the Tang SoC |
| `test` | all three target groups | Unit, smoke, and regression |
| `lint` | `bash scripts/lint_rtl.sh` | Warning-enabled syntax/elaboration plus explicit core/SoC roots |

The regression list includes M3E-1/M3E-2 programs and M3E-3/M3E-4 cache,
burst-AXI, MemManage, DWT/FPB/trace, SWJ-DP/MEM-AP, write-back SRAM, cache
coherence, cached AXI/APB SoC, MPU-fault, UART, QSPI, GPIO, shared AXI-register
adapter, and peripheral-routing benches.

On Windows without native Icarus, `.\scripts\run_tests.ps1` delegates to
`make test` in Ubuntu WSL. With native `iverilog`/`vvp`, that helper currently
runs the smoke simulation only.

## Focused Direct Commands

The following commands bypass `make` for a focused debug:

```bash
# Precise MemManage vector-4 delivery and escalation.
iverilog -g2005 -Wall -I rtl -I sim -s tb_root_memmanage \
    -o /tmp/tb_root_memmanage.vvp \
    rtl/*.v rtl/core/*.v rtl/debug/*.v rtl/memory/*.v \
    rtl/subsystem/*.v rtl/bus/*.v rtl/cache/*.v \
    sim/m3_memory_model.v sim/tb_root_memmanage.v
vvp /tmp/tb_root_memmanage.vvp

# Associative/LRU and WB-WA/WT cache behavior.
iverilog -g2005 -Wall -I rtl -I sim -s tb_m3_data_cache \
    -o /tmp/tb_m3_data_cache.vvp \
    sim/cache/tb_m3_data_cache.v rtl/cache/m3_data_cache.v
vvp /tmp/tb_m3_data_cache.vvp

# AXI4 INCR burst protocol, ordering, and errors.
iverilog -g2005 -Wall -I rtl -I sim -s tb_m3_axi4_burst_master \
    -o /tmp/tb_m3_axi4_burst_master.vvp \
    sim/bus/tb_m3_axi4_burst_master.v \
    sim/m3_axi4_burst_memory_model.v \
    rtl/bus/m3_axi4_burst_master.v
vvp /tmp/tb_m3_axi4_burst_master.vvp

# Core DWT/FPB/trace/vector-catch integration.
iverilog -g2005 -Wall -I rtl -I sim -s tb_m3_core_debug \
    -o /tmp/tb_m3_core_debug.vvp \
    rtl/*.v rtl/core/*.v rtl/debug/*.v rtl/memory/*.v \
    rtl/subsystem/*.v rtl/bus/*.v rtl/cache/*.v \
    sim/m3_memory_model.v sim/debug/tb_m3_core_debug.v
vvp /tmp/tb_m3_core_debug.vvp

# Physical SWD/JTAG SWJ-DP and MEM-AP protocol.
iverilog -g2005 -Wall -I rtl -I sim -I sim/debug -s tb_m3_swj_dp \
    -o /tmp/tb_m3_swj_dp.vvp \
    sim/debug/tb_m3_swj_dp.v sim/debug/m3_dap_apb_memory.v \
    rtl/debug/m3_swj_dp.v rtl/debug/m3_mem_ap.v
vvp /tmp/tb_m3_swj_dp.vvp

# APB FIFO UART.
iverilog -g2005 -Wall -I rtl -I sim -s tb_m3_uart \
    -o /tmp/tb_m3_uart.vvp \
    sim/peripherals/tb_m3_uart.v rtl/peripherals/m3_uart.v
vvp /tmp/tb_m3_uart.vvp

# AXI QSPI single/dual/quad command and FIFO behavior.
iverilog -g2005 -Wall -I rtl -I sim -s tb_m3_qspi \
    -o /tmp/tb_m3_qspi.vvp \
    sim/peripherals/tb_m3_qspi.v rtl/peripherals/m3_qspi.v \
    rtl/bus/m3_axi4_register_slave.v
vvp /tmp/tb_m3_qspi.vvp

# AXI GPIO pads, atomic aliases, and interrupts.
iverilog -g2005 -Wall -I rtl -I sim -s tb_m3_gpio \
    -o /tmp/tb_m3_gpio.vvp \
    sim/peripherals/tb_m3_gpio.v rtl/peripherals/m3_gpio.v \
    rtl/bus/m3_axi4_register_slave.v
vvp /tmp/tb_m3_gpio.vvp

# SoC cached AXI/APB, debug routing, and trace boundary.
iverilog -g2005 -Wall -I rtl -I sim -I sim/debug -s tb_m3_soc \
    -o /tmp/tb_m3_soc.vvp \
    rtl/*.v rtl/core/*.v rtl/debug/*.v rtl/memory/*.v \
    rtl/subsystem/*.v rtl/bus/*.v rtl/cache/*.v \
    sim/m3_memory_model.v sim/m3_axi_shared_memory_model.v \
    sim/m3_axi4_burst_memory_model.v sim/m3_apb_test_reg.v \
    sim/tb_m3_soc.v
vvp /tmp/tb_m3_soc.vvp +MEMFILE=tests/soc_cache_axi_apb.hex
```

The shared `run_regression.sh` wrapper supplies the required memory models and
plusargs, so prefer `make test-regression` for a complete run.

## Memory and Bus Models

The testbenches use:

- `sim/m3_memory_model.v`: independent ready/error instruction/data ports,
  configurable wait states, little-endian byte lanes, injected errors, and a
  warning-free loader for byte-per-line hex files with optional `@address`
  directives;
- `sim/m3_axi_shared_memory_model.v`: shared full-AXI4 memory for cache and SoC
  tests, including burst attributes, 4 KiB checks, AW/W order, and injected
  read/write errors;
- `sim/m3_axi4_burst_memory_model.v`: focused full-AXI4 burst slave;
- `sim/m3_apb_test_reg.v`: immediate-response APB register for integration;
  and
- `sim/debug/m3_dap_apb_memory.v`: APB memory/error target for SWD/JTAG tests.

The core-side contract holds request address, write data, and strobes stable
until `ready` or `error`. The cache burst contract holds command fields until
`burst_ready` or `burst_error`. AXI AW/W handshake independently and a write
completes on B; reads complete on final `RLAST`. APB requests remain stable
through SETUP and ACCESS.

## Unit Coverage

The `make test-unit` flow covers:

- register file, PSR, IT state, address generation, fetch, bus controller,
  decoder, ALU, multiplier, and divider;
- NVIC, SysTick, SCB, exception arbiter, and SCS;
- CoreDebug register/control unit;
- two-way associative instruction and data caches, including hit/miss,
  LRU conflict replacement, bypass, wait states, line/all maintenance,
  write-back dirty eviction, write-through, partial writes, and errors;
- PMSAv7 MPU register/alias behavior, default-map attributes, overlap
  priority, subregions, XN, permissions, background access, and attributes;
- full AXI4 burst master and APB burst adapter behavior;
- full AXI4 single-beat register-slave conversion, AW/W ordering, reads, and
  protocol-error responses;
- UART APB, FIFO, serial framing, loopback, error, and interrupt behavior;
- QSPI/4-wire SPI clock modes, lane widths, command sequencing, FIFOs, and
  interrupts;
- GPIO pad direction, atomic aliases, write strobes, edge status, and
  interrupts;
- DWT, FPB, trace queue, and system-debug register integration; and
- SWD/JTAG SWJ-DP framing, DP/AP accesses, posted AP block reads, APB
  waits/errors, and sticky status.
- `SYSRESETREQ` and `VECTRESET` processor restart through the reset vector,
  including the pyOCD default reset and `sw_core` reset paths.
- SWD synchronization stress plus hard-coded raw request vectors for DPIDR,
  CTRL/STAT, SELECT, and AP DRW read/write parity and direction.

## Integrated Program Coverage

The regression includes the M3E-1 instruction and exception programs plus:

- CoreDebug halt, register read/write, single-step, and resume;
- precise MemManage vector-4 data and instruction faults, disabled
  escalation, BASEPRI masking, nested priority, and later-beat precision;
- cached AXI/APB memory activity, legacy debug APB, SWD CoreDebug halt/resume,
  SWD FPB register access, SWD SCS CPUID access, and trace-boundary event
  emission in `tb_m3_soc`;
- DWT watchpoints, FPB breakpoints/remap, compact trace, and HardFault vector
  catch in `tb_m3_core_debug`;
- WB SRAM write-hit dirtying, ordered clean-then-I-cache-invalidate,
  Code-region WT self-modifying code, APB-write exclusion, and mid-burst error
  recovery in `tb_m3_soc_wb_sram`;
- shared-memory data write-through/write-back coherence in
  `tb_m3_soc_coherence`;
- MPU rejection with no AXI or APB transaction in
  `tb_m3_soc_mpu_fault`;
- CPU-issued UART, QSPI, and GPIO accesses with the D-cache enabled, proving
  device-region bypass, internal responses, and no external-bus escape in
  `tb_m3_soc_cpu_peripherals`; and
- existing reset, arithmetic, signed/unaligned subword and Thumb-2 memory,
  LDRD/STRD, call-stack, IT, SVC, IRQ, SysTick, exclusive, HardFault, and
  EXC_RETURN tests.

`make test` is the authoritative full-suite status. The focused M3E-3 benches
print individual PASS lines such as `PASS: precise MemManage delivery`,
`PASS: m3_axi4_burst_master`, `PASS: core FPB/DWT/trace/debug integration`,
and `PASS: cached AXI/APB SoC with debug APB, SWD/JTAG DAP, and trace`.

## Debugging

Several program tests accept a `+TRACE` plusarg:

```bash
vvp /tmp/m3_regression/tb_root_irq.vvp +TRACE
```

CoreDebug accesses use the SoC debug APB port and the register offsets
documented in [DEBUG_NOTES.md](DEBUG_NOTES.md). The external SoC APB aperture
used by integration tests is `0xE0040000-0xE00FFFFF`; the internal UART owns
`0xE0041000-0xE0041FFF`. Physical SWD and JTAG protocol details are in
[DAP_NOTES.md](DAP_NOTES.md).

The smoke test accepts:

```text
 +MEMFILE=<path>
+MAX_CYCLES=<decimal>
+RESET_CYCLES=<decimal>
+EXPECT_FETCH_ADDR=<hex>
+FAIL_ON_LOCKUP=0|1
```

## Coverage Limits

The regression is deterministic and directed; it is not a randomized
architectural reference-model comparison. It does not exercise an external
commercial debug probe, full multi-master cache coherence, commercial
ETM/ITM/TPIU protocols, DebugMonitor exception delivery, multi-ID/multiple
outstanding AXI operation, or AP bank/CSW modes beyond the documented DAP
subset. See [COMPATIBILITY.md](COMPATIBILITY.md) for the complete
supported/limited boundary.
