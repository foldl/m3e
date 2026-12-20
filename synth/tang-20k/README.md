# Tang-20K FPGA Bring-up

This Gowin project targets `GW2A-LV18PG256C8/I7` with a resource-reduced
`cortex_m3_soc_ahb` profile. The CPU, NVIC, SysTick, AHB-Lite/APB fabric, UART,
AHB QSPI/SPI, AHB GPIO, CoreDebug, and SWD transport remain enabled. The MPU
and instruction/data caches are compiled out to fit the 20K device. The
integration exposes only AHB-Lite memory masters, not the optional AXI profile.

## Memory and firmware

`rtl/memory/m3_ahb_lite_dual_port_ram.v` provides the vendor-neutral AHB-Lite
instruction/data memory interface. The Tang build uses
`src/m3_ahb_ram_storage_gowin.v` for the parameterized byte-writable storage
and Gowin inference directives. It defaults to 32 KiB through `m3e_top`'s
`RAM_BYTES` parameter. The same physical memory is aliased at:

- `0x00000000-0x00007FFF`, for the reset vector table and low code
- `0x20000000-0x20007FFF`, for the architectural SRAM window

`examples/hello_world/main.c` configures the UART for 115200 baud and
transmits `Hello world` after reset. It uses the common C runtime and driver
code in `sdk/`. `firmware.hex` is the little-endian, 32-bit word-oriented FPGA
image, while `impl/firmware_bytes.hex` is the byte-oriented simulation image.
The FPGA configuration initializes the RAM at power-up; the physical SWD
MEM-AP in this design does not expose general system memory.

The 27 MHz oscillator feeds a Gowin `CLKDIV` configured for divide-by-two, so
the SoC runs at 13.5 MHz. `BAUDDIV=117` produces approximately 115385 baud
(+0.16% versus 115200). Rebuild after editing the C application. Set
`CMSIS_DIR` to the CMSIS `Include` directory, then run:

```powershell
.\build_firmware.ps1
```

The script invokes the common SDK Makefile through WSL. No machine-specific
CMSIS or toolchain path is stored in the source.

The cacheless SoC aligns halfword instruction-fetch requests to a 32-bit word
before issuing the AHB read; the fetch unit then selects the requested halfword.
For 32-bit Thumb instructions it also inserts one request-low cycle between the
two halfword reads so the AHB burst master can accept the second read.

The AHB RAM controller serializes each physical data-port access, so read and
write requests never overlap. GowinSynthesis nevertheless infers the unsupported
read-before-write DPB mode for this true-dual-port RAM. After synthesis,
`synth.tcl` validates that all 16 inferred RAM-slice parameters are in that
mode and rewrites them to normal write mode before place and route. The default
32 KiB size keeps the design within the device's 46 BSRAM blocks. Set
`RAM_BYTES` to another power-of-two size (at least four bytes) when instantiating
`m3e_top`; its address width, word count, and window checks are derived
automatically.

## Board interfaces

The top-level RTL is `src/m3e_top.v`:

| Port | Function |
|---|---|
| `clk`, `reset_n` | System clock and active-low reset |
| `uart_txd`, `uart_rxd` | 8N1 UART |
| `qspi_sclk`, `qspi_cs_n`, `qspi_io[3:0]` | Quad QSPI or conventional 4-wire SPI |
| `gpio[31:0]` | 32 bidirectional GPIO pads |
| `debug[7:0]` | DAP ACK/phase diagnostic bus for logic-analyzer probing |
| `swclk`, `swdio` | Physical two-wire SWD debug |
| `status_led[3:0]` | `{fault, lockup, core_halted, sleep}` |

The UART, QSPI, and GPIO interrupt outputs feed external IRQs 0, 1, and 2.
Assigned board pins are:

| Signal | Pin |
|---|---|
| `clk` (27 MHz) | H11 |
| `reset_n` | T5 |
| `uart_txd` | M11 |
| `uart_rxd` | T13 |
| `qspi_sclk` | T7 |
| `qspi_cs_n` | P8 |
| `qspi_io[0]` / MOSI | T6 |
| `qspi_io[1]` / MISO | R8 |
| `qspi_io[2]` | P6 |
| `qspi_io[3]` | T8 |
| `swclk` | T9 |
| `swdio` | P9 |
| `status_led[3:0]` | N16, N14, L14, L16 (debug PC[3:0]) |
| `debug[7:0]` | N8, N7, D11, B11, C12, A14, A15, E15 |

`N9` is a configuration/SSPI pin. The build script enables
`-use_sspi_as_gpio 1` so it can be used as `gpio[6]` after configuration.

Every hardware build must retain a useful diagnostic assignment on
`debug[7:0]`. The current DAP map is `debug[1:3] = ACK[0:2]` and
`debug[5:7] = SWD phase[0:2]`. With the analyzer wiring in `AGENTS.md`, this
keeps request and ACK state visible while `D0`/`D4` carry SWCLK/SWDIO.

## Build

Run from this directory:

```powershell
& "gw_sh.exe" synth.tcl
```

Gowin 1.9.12.04 does not expose a configurable synthesis/place-and-route
thread count in its Tcl command guide. Its synthesis engine performs internal
parallel optimization, but the monolithic `run syn` / `run pnr` flow has no
documented `-jobs` or thread-count option to tune.

Program the generated bitstream into FPGA SRAM only, without modifying SPI
flash:

```powershell
& "programmer_cli.exe" `
    --device GW2A-18C --operation_index 2 --fsFile impl\pnr\m3e.fs
```

The assigned board pins are declared in `src/m3e.cst`. The timing constraints
in `src/m3e.sdc` define both the 27 MHz board oscillator and the generated
13.5 MHz system clock.

With Gowin 1.9.12.04, the AHB/SPI/SWD build uses 15,452 logic cells
(14,424 LUTs and 980 ALUs), 4,617 registers, and 16 of 46 BSRAM blocks.
Synthesis, placement, routing, and bitstream generation complete without
warnings. The generated 13.5 MHz system clock has zero setup/hold violations
and reports an Fmax of 16.176 MHz.

The reduced feature set is selected in `src/m3e_top.v`:

```systemverilog
cortex_m3_soc_ahb #(
    .ENABLE_MPU(1'b0),
    .ENABLE_DEBUG(1'b1),
    .ENABLE_CACHES(1'b0)
) soc (...);
```

The AHB profile retains APB only for the UART and external non-cacheable
fallback. QSPI and GPIO are decoded as internal AHB slaves, and the cacheless
CPU path reaches them directly rather than tunneling through APB.

`CONTROL.SPI_4WIRE=1` selects conventional SPI on the same six-pin header:
P6 is MOSI, R8 is MISO, T6 is SCLK, and T7 is CS_n. The SDK exposes this mode
through `m3e/spi.h`. SWD uses T9/P9 and exposes the educational SWJ-DP and
MEM-AP debug path to CoreDebug and SCS.

The SWD pins are in bank 3, whose board `VCCO3` rail is 3.3 V. The SWD pins are
therefore constrained as `LVCMOS33`; a normal 3.3 V-referenced CMSIS-DAP probe
can be connected directly.

For bring-up, set `m3e_top.DAP_UART_MONITOR=1` to temporarily replace the
application UART with a 115200-baud diagnostic stream. It emits
`A5 <dap_debug_state> <phase-history> 5A` frames, where bits 1-6 of the history
byte record every SWD phase reached since reset. The parameter defaults to `0`.

Run the focused Thumb-2 UART SoC simulation from WSL:

```bash
cd "$(git rev-parse --show-toplevel)"
./scripts/run_tang_sim.sh
```

This test boots the compiler-generated C image through the cacheless SoC,
decodes the UART serial stream, and requires
`PASS: cacheless SoC Thumb-2 UART Hello world`.
