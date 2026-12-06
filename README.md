# Cortex-M3 Educational Core

A readable Verilog implementation of an ARMv7-M Cortex-M3-compatible integer
core and an integrated simulation SoC. The project targets architectural
behavior and explicit interfaces, not exact commercial Cortex-M3 pipeline
timing.

The current M3E-4 implementation includes:

- Thumb and Thumb-2 instruction decode, scalar ALU, shifts, multiply, and
  iterative divide
- register file, banked stack pointers, APSR/xPSR, IT state, and reset-vector
  boot through a halfword-accurate fetch unit
- byte, halfword, word, exclusive, and multiple-register memory paths
- precise MemManage vector-4 delivery for MPU violations, with `CFSR`
  instruction/data violation status, `MMFAR` for rejected data beats,
  `SHCSR.MEMFAULTPENDED/MEMFAULTACT`, and HardFault escalation when vector 4
  is disabled or priority-blocked
- NVIC, SysTick, SCB, and PPB system-control paths
- two-way set-associative instruction and data caches: 16 sets, 16-byte lines,
  true LRU, read-only I-cache, and WB write-allocate plus WT D-cache paths
- clean, invalidate, and clean-invalidate maintenance, dirty-line burst
  writeback, and ordered single-core self-modifying-code coherence
- an eight-region PMSAv7 MPU subset with enforced default-map XN/cache
  attributes, permission, execute-never, overlap, and alias-register behavior
- full AXI4 INCR burst instruction and data masters with one-bit IDs, 1-4
  32-bit beats, byte strobes, `WLAST`/`RLAST`, and burst error handling
- CoreDebug halting debug, DWT watchpoints/cycle counter, FPB
  breakpoint/remap, DEMCR vector catch, and a compact core trace port
- physical SWD/JTAG SWJ-DP and one word-only MEM-AP, routed through the SoC
  debug APB to CoreDebug, DWT/FPB, and SCS
- an APB UART with independent 16-byte TX/RX FIFOs, programmable baud divisor,
  framing/overrun status, serial pins, and an interrupt output
- an AXI QSPI controller with mode 0-3, programmable clocking, single/dual/quad
  lanes, command/address/dummy/data sequencing, and FIFO-backed indirect
  transfers
- an AXI 32-pad GPIO controller with direction/output/input registers and
  atomic set, clear, toggle, and interrupt controls
- `cortex_m3_soc`, with independent instruction/data AXI4 burst masters,
  internal QSPI/GPIO/UART decode, external AXI/APB fallback apertures, a shared
  legacy/external debug APB router, and physical SWD/JTAG pins

The default memory map is part of the MPU contract even while the MPU is
disabled: Code (`0x00000000-0x1FFFFFFF`) and `0x80000000-0x9FFFFFFF` are Normal
WT cacheable; SRAM (`0x20000000-0x3FFFFFFF`) and
`0x60000000-0x7FFFFFFF` are Normal WB cacheable+bufferable; peripheral, device,
and system regions are non-cacheable and instruction-XN.

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the core and SoC
interfaces, [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md) for the exact
supported/limited boundary, and [docs/M3E-4_PLAN.md](docs/M3E-4_PLAN.md) for
the current delivery record.

## Requirements

- Icarus Verilog 12 or later, including `vvp`
- Bash and `make` for the test scripts

On Windows, the easiest setup used by this repository is Ubuntu under WSL:

```bash
sudo apt-get update
sudo apt-get install iverilog
```

The local `runtime/` directory is intentionally ignored by Git and is not part
of the build or test contract.

## Run Tests

From a Bash or WSL shell at the repository root:

```bash
make test-unit
make test-smoke
make test-regression
make test
make lint
```

`make test-unit` runs directed leaf and subsystem tests. `make test-smoke`
runs the bounded core smoke simulation. `make test-regression` runs the full
directed integration list, including cache, burst-AXI, MemManage, DWT/FPB/trace,
SWJ-DP/MEM-AP, cached SoC, write-back, and coherence benches. `make test` runs
all three groups. `make lint` performs warning-enabled Icarus elaboration and
explicitly elaborates both `cortex_m3_core` and `cortex_m3_soc`.

On Windows without native Icarus, `.\scripts\run_tests.ps1` delegates to
`make test` in Ubuntu WSL. If native `iverilog` and `vvp` are available, that
PowerShell helper runs only the smoke simulation.

The scripts print a clear PASS/FAIL result and return a non-zero status on
failure. Direct commands for focused benches are listed in
[docs/TESTING.md](docs/TESTING.md).

## Source Layout

| Path | Purpose |
|---|---|
| `docs/` | architecture, compatibility, subsystem contracts, plan, and test notes |
| `rtl/cortex_m3_core.v` | reusable processor core with ready/error memory and debug/trace ports |
| `rtl/cortex_m3_soc.v` | M3E-4 SoC wrapper with caches, MPU, debug, AXI/APB, peripherals, and SWJ-DP |
| `rtl/core/` | fetch, decode, datapath, register, and bus modules |
| `rtl/subsystem/` | NVIC, SysTick, SCB, and exception support |
| `rtl/cache/` | associative instruction and data caches |
| `rtl/memory/` | PMSAv7 MPU and default memory attributes |
| `rtl/debug/` | CoreDebug, DWT, FPB, trace, SWJ-DP, and MEM-AP |
| `rtl/bus/` | full AXI4 burst, AXI4-Lite, and APB adapters |
| `rtl/peripherals/` | FIFO UART, QSPI controller, and 32-pad GPIO |
| `sim/` | unit, protocol, and program-level testbenches |
| `scripts/` | simulation runners and regression lists |
| `synth/tang-prime/` | Gowin GW2A-18C FPGA top, 64 KiB RAM, and build script |

## Design Policy

The RTL favors clear architectural behavior over reproducing the commercial
Cortex-M3 r2p0 pipeline. Memory is variable latency, every request holds its
attributes stable until completion, and instructions are committed at
architectural boundaries. The AXI masters use one outstanding transaction per
master and fixed ID zero. The educational caches and SoC provide single-core
maintenance-based coherence, not a multi-master protocol.

True remaining limits include DebugMonitor exception delivery, commercial
ETM/ITM/TPIU packet protocols, multi-ID/multi-outstanding AXI/interleaving,
full AP bank/CSW behavior, and integrated reset-catch retention. The Tang
Prime GW2A-18C project under `synth/tang-prime/` provides the FPGA memory
wrapper, board top, and Gowin build flow; physical pin locations remain
user-supplied. The detailed boundaries are in
[docs/COMPATIBILITY.md](docs/COMPATIBILITY.md),
[docs/DAP_NOTES.md](docs/DAP_NOTES.md), and
[docs/DEBUG_NOTES.md](docs/DEBUG_NOTES.md).
