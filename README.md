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

## Tang-20K FPGA Build

The [Tang-20K project](synth/tang-20k/README.md) targets the Gowin
`GW2A-LV18PG256C8/I7`. It uses a resource-reduced M3E profile with the CPU,
NVIC, SysTick, AXI/APB fabric, UART, QSPI, and GPIO enabled. Caches, MPU, and
debug/trace logic are omitted to fit the 20K device.

The board runs at 27 MHz. Build the firmware through WSL:

```powershell
$env:CMSIS_DIR = "<CMSIS>\Include"
.\synth\tang-20k\build_firmware.ps1
```

The project includes its Gowin pin constraints, timing constraints, firmware
image, board top, and UART simulation flow. See the
[Tang-20K guide](synth/tang-20k/README.md) for synthesis, simulation, and
programming details.

## Zynq-7020 FPGA Build

The [Zynq-7020 project](synth/z7020/README.md) targets
`xc7z020clg484-2` and runs the M3E SoC in programmable logic. It does not use
the Zynq processing system.

- M19 is a 40 MHz input. A divide-by-two stage supplies the 20 MHz internal
  system clock; the 40 MHz configuration does not close timing.
- UART uses TX `H15` and RX `J15` at 115200 8N1.
- QSPI uses `G21`, `J21`, `M21`, `H22`, `J22`, and `K21`.
- SWD uses `M22` and `N22`.
- Logic-analyzer inputs D7-D0 map to program-counter bits 7-0 on `P21`,
  `R21`, `R20`, `G20`, `H20`, `J20`, `K19`, and `N20`.
- The GPIO controller is present, but no external GPIO pads are assigned
  because no board GPIO pin map is currently provided.

The AXI RAM wrapper under `rtl/` is vendor-neutral. The Zynq build selects the
XPM storage backend in `synth/z7020/src/m3_axi_ram_storage_xpm.v`; simulation
and portable targets use `rtl/memory/m3_axi_ram_storage_portable.v`.

Build the Zynq firmware through WSL:

```powershell
$env:CMSIS_DIR = "<CMSIS>\Include"
.\synth\z7020\build_firmware.ps1
```

The project includes the Vivado regression and implementation flow. COM4 has
been verified at 115200 8N1, and the current implementation closes timing with
WNS `+13.119 ns`. The hardware flow loads the bitstream into volatile FPGA
configuration RAM through JTAG; it does not program QSPI flash. See the
[Zynq-7020 guide](synth/z7020/README.md) for all commands and pin details.

## Requirements

- Icarus Verilog 12 or later, including `vvp`
- Bash and `make` for the test scripts
- GNU Arm Embedded GCC for building C applications
- A CMSIS `Include` directory containing `core_cm3.h`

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
make test-sdk CMSIS_DIR="$CMSIS_DIR"
make test
make lint
```

`make test-unit` runs directed leaf and subsystem tests. `make test-sdk`
builds the C Hello World application and boots the generated image in the
cycle-level Tang SoC simulation. `make test-smoke`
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
| `sdk/` | CMSIS-based C runtime, startup, linker script, and drivers |
| `examples/` | Bare-metal applications built against the common SDK |
| `sim/` | unit, protocol, and program-level testbenches |
| `scripts/` | simulation runners and regression lists |
| `synth/tang-20k/` | Resource-reduced Gowin GW2A-18C FPGA top and board build |
| `synth/z7020/` | Zynq-7020 XPM RAM backend, Vivado build, programming, and UART checks |

## Design Policy

The RTL favors clear architectural behavior over reproducing the commercial
Cortex-M3 r2p0 pipeline. Memory is variable latency, every request holds its
attributes stable until completion, and instructions are committed at
architectural boundaries. The AXI masters use one outstanding transaction per
master and fixed ID zero. The educational caches and SoC provide single-core
maintenance-based coherence, not a multi-master protocol.

True remaining limits include DebugMonitor exception delivery, commercial
ETM/ITM/TPIU packet protocols, multi-ID/multi-outstanding AXI/interleaving,
full AP bank/CSW behavior, and integrated reset-catch retention. The
Tang-20K and Zynq-7020 projects under `synth/` provide their board tops,
vendor-specific memory backends, pin constraints, and FPGA build flows. The
detailed architectural boundaries are in
[docs/COMPATIBILITY.md](docs/COMPATIBILITY.md),
[docs/DAP_NOTES.md](docs/DAP_NOTES.md), and
[docs/DEBUG_NOTES.md](docs/DEBUG_NOTES.md).

## License

All source code in this repository is licensed under the MIT License.

The ARM architecture and technical reference manuals under `docs/` are
third-party copyrighted documentation. They are not relicensed under MIT and
remain subject to ARM's copyright and usage terms.
