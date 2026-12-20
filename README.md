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
- an AHB/AXI QSPI controller with mode 0-3, programmable clocking,
  single/dual/quad lanes, standard 4-wire MOSI/MISO mode, and FIFO-backed
  indirect transfers
- an AXI 32-pad GPIO controller with direction/output/input registers and
  atomic set, clear, toggle, and interrupt controls
- `cortex_m3_soc`, with selectable independent AHB-Lite or AXI4 instruction/data
  burst masters, internal QSPI/GPIO/UART decode, external bus/APB fallback
  apertures, a shared legacy/external debug APB router, and physical SWD/JTAG
  pins
- `cortex_m3_soc_ahb`, the AHB-only integration used by the FPGA tops; its
  interface contains no AXI ports, while the optional AXI profile remains
  available through `cortex_m3_soc`

## SoC Block Diagram

The diagram shows the current Zynq-7020 flash configuration. It uses the
AHB-only integration so the processor, instruction cache, and DAP all reach
the same QSPI/W25Q64 engine.

```mermaid
flowchart LR
    subgraph SOC["M3E SoC in Zynq-7020 programmable logic — clk_sys = 20 MHz"]
        direction LR

        subgraph CPU["Processor"]
            CORE["Cortex-M3 core<br/>Thumb-2 ALU · NVIC · SysTick · MPU"]
            ICACHE["Instruction cache<br/>16-byte lines"]
            DCACHE["Data cache<br/>compiled out on Zynq"]
        end

        subgraph FAB["Memory fabric"]
            IFAB["AHB-Lite instruction fabric"]
            DFAB["AHB-Lite data fabric<br/>CPU / debug arbiter"]
            APB["APB bridge"]
        end

        subgraph MEM["Memory"]
            BOOT["4 KiB initialized boot RAM<br/>0x00000000<br/>reset + jump to flash"]
            RAMI["32 KiB XPM instruction bank"]
            RAMD["32 KiB XPM data bank<br/>writes mirrored to I bank"]
            FLASH["QSPI controller + W25Q64<br/>XIP / program / erase engine"]
        end

        subgraph PER["Peripherals"]
            UART["FIFO UART<br/>0xE0041000"]
            GPIO["32-pad GPIO<br/>0x40001000"]
        end

        subgraph DBG["Debug"]
            SWJ["SWJ-DP + MEM-AP"]
            SYSDBG["CoreDebug · DWT · FPB · SCS"]
        end

        CORE -->|"instruction fetch"| ICACHE
        CORE -->|"load / store"| DCACHE
        ICACHE --> IFAB
        DCACHE --> DFAB
        SWJ -.->|"DAP system-memory access"| DFAB
        SWJ -->|"debug APB"| SYSDBG

        IFAB -->|"reset vectors / boot code"| BOOT
        IFAB --> RAMI
        IFAB -->|"XIP read<br/>0x00010000-0x0080FFFF"| FLASH
        DFAB -->|"boot literals / DAP update"| BOOT
        DFAB --> RAMD
        DFAB -->|"XIP write / indirect QSPI<br/>0x40000000"| FLASH
        DFAB --> GPIO
        DFAB --> APB
        APB --> UART
    end

    CLOCK["40 MHz M19<br/>divide by 2 + BUFG"] --> SOC
    RESET["reset_n G21<br/>synchronized release"] --> SOC
    DAP["CMSIS-DAP probe"] -->|"SWD: R21 / P21"| SWJ
    FLASH <-->|"SCK K19 · CS_n R20<br/>IO0 N20 · IO1 G20<br/>IO2 H20 · IO3 J20"| FLASHCHIP["W25Q64FV<br/>8 MiB"]
    UART <-->|"TX H15 · RX J15"| SERIAL["UART host<br/>115200 8N1"]
    GPIO -.-> PADS["GPIO pads<br/>not assigned on this board"]
```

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
NVIC, SysTick, AHB-Lite/APB fabric, UART, AHB QSPI/conventional SPI, AHB GPIO,
CoreDebug, and physical SWD enabled. Caches and the MPU are omitted to fit the
20K device.

The board oscillator runs at 27 MHz; a Gowin divide-by-two clock resource
supplies the SoC and RAM at 13.5 MHz. Build the firmware through WSL:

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
- Active-low reset uses `G21`.
- QSPI uses SCK `K19`, CS_n `R20`, IO0 `N20`, IO1 `G20`, IO2 `H20`, and
  IO3 `J20`.
- SWD uses SWCLK `R21` and SWDIO `P21`.
- The GPIO controller is present, but no external GPIO pads are assigned
  because no board GPIO pin map is currently provided.

The Zynq build enables the instruction cache only for the flash XIP window and
uses the `m3_w25q64_ahb` execute-in-place and programming engine. Boot RAM and
ordinary system RAM remain executable but bypass the instruction cache. The
complete 8 MiB
flash window is mapped at `0x0001_0000-0x0080_FFFF`; the indirect QSPI
registers remain at `0x4000_0000`. A bitstream-initialized 4 KiB XPM boot RAM
owns `0x0000_0000-0x0000_0FFF`. It exits retained flash modes, prepares QE for
the optional indirect quad path, loads the initial stack pointer, relocates
VTOR, enables ICache, and branches to flash. Because its physical storage is
writable RAM, CMSIS-DAP can replace the bootloader without rebuilding the FPGA
image; the replacement persists across core resets and is lost when the FPGA is
reconfigured. A debugger-initiated processor reset invalidates the instruction
cache and XIP line caches without erasing boot RAM, so the updated bootloader
is fetched from its first instruction. The 32 KiB XPM RAM is mapped only at
`0x2000_0000-0x2000_7FFF` and is not preloaded with firmware. The Zynq build
selects the two-bank backend in
`synth/z7020/src/m3_ahb_ram_storage_xpm.v`; simulation uses the portable AHB
backend in `rtl/memory/m3_ahb_ram_storage_portable.v`.

Build the Zynq firmware through WSL:

```powershell
$env:CMSIS_DIR = "<CMSIS>\Include"
.\synth\z7020\build_firmware.ps1
```

The project includes the Vivado regression and implementation flow. A
CMSIS-DAP probe can erase, program, verify, and boot an application in the
W25Q64; the 50-digit Pi example has been run successfully from flash through
the instruction cache. XIP line fills use stateless `3Bh` Fast Read Dual Output;
the bootloader can select either 3Bh dual or 03h single-lane through QSPI
`XIP_MODE`; IO2/IO3 remain actively high as `/WP` and `/HOLD` throughout the
data phase. The indirect QSPI controller retains generic `6Bh` quad support. See the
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
| `rtl/cortex_m3_soc.v` | M3E-4 SoC wrapper with caches, MPU, debug, selectable AHB/AXI memory fabric, APB peripherals, and SWJ-DP |
| `rtl/cortex_m3_soc_ahb.v` | AHB-only SoC facade used by the Tang-20K and Zynq-7020 integrations |
| `rtl/core/` | fetch, decode, datapath, register, and bus modules |
| `rtl/subsystem/` | NVIC, SysTick, SCB, and exception support |
| `rtl/cache/` | associative instruction and data caches |
| `rtl/memory/` | PMSAv7 MPU and default memory attributes |
| `rtl/debug/` | CoreDebug, DWT, FPB, trace, SWJ-DP, and MEM-AP |
| `rtl/bus/` | AHB-Lite, full AXI4 burst, AXI4-Lite, and APB adapters |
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
