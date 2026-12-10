# Tang-20K FPGA Bring-up

This Gowin project targets `GW2A-LV18PG256C8/I7` with a resource-reduced
`cortex_m3_soc` profile. The CPU, NVIC, SysTick, AHB-Lite/APB fabric, UART,
AHB QSPI, and AHB GPIO remain enabled. The MPU, instruction/data caches, and
debug/trace logic are compiled out to fit the 20K device.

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

At the board's 27 MHz clock, `BAUDDIV=234` produces approximately 115385 baud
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
| `qspi_sclk`, `qspi_cs_n`, `qspi_io[3:0]` | QSPI, suitable for an SD card |
| `gpio[31:0]` | 32 bidirectional GPIO pads |
| `debug[7:0]` | CPU `program_counter[7:0]` for logic-analyzer probing |
| `swclk`, `swdio` | Reserved; disabled in the reduced profile |
| `tck`, `tms`, `tdi`, `tdo` | Reserved; disabled in the reduced profile |
| `status_led[3:0]` | `{fault, lockup, core_halted, sleep}` |

The UART, QSPI, and GPIO interrupt outputs feed external IRQs 0, 1, and 2.
Assigned board pins are:

| Signal | Pin |
|---|---|
| `clk` (27 MHz) | H11 |
| `reset_n` | T5 |
| `uart_txd` | M11 |
| `uart_rxd` | T13 |
| `status_led[3:0]` | N16, N14, L14, L16 (debug PC[3:0]) |
| `debug[7:0]` | N8, N7, D11, B11, C12, A14, A15, E15 |

`N9` is a configuration/SSPI pin. The build script enables
`-use_sspi_as_gpio 1` so it can be used as `gpio[6]` after configuration.

## Build

Run from this directory:

```powershell
& "gw_sh.exe" synth.tcl
```

Program the generated bitstream into FPGA SRAM only, without modifying SPI
flash:

```powershell
& "programmer_cli.exe" `
    --device GW2A-18C --operation_index 2 --fsFile impl\pnr\m3e.fs
```

The assigned board pins are declared in `src/m3e.cst`. The timing constraint
in `src/m3e.sdc` assumes the Tang-20K 27 MHz oscillator.

With Gowin 1.9.12.04, the AHB build uses 11,385 LUTs, 680 ALUs, 3,229
registers, and 16 of 46 BSRAM blocks. Synthesis, placement, routing, and
bitstream generation complete successfully. The current placed design reports
an actual Fmax of 22.881 MHz against the board's 27 MHz constraint, with
`-6.667 ns` worst setup slack. The limiting path is inside the cacheless CPU
fetch/decode datapath, not the AHB bus; timing closure remains outstanding.

The reduced feature set is selected in `src/m3e_top.v`:

```systemverilog
cortex_m3_soc #(
    .ENABLE_MPU(1'b0),
    .ENABLE_DEBUG(1'b0),
    .ENABLE_CACHES(1'b0),
    .USE_AHB(1'b1)
) soc (...);
```

The AHB profile retains APB only for the UART and external non-cacheable
fallback. QSPI and GPIO are decoded as internal AHB slaves, and the cacheless
CPU path reaches them directly rather than tunneling through APB.

Run the focused Thumb-2 UART SoC simulation from WSL:

```bash
cd /mnt/c/projects/fpga/m3e
./scripts/run_tang_sim.sh
```

This test boots the compiler-generated C image through the cacheless SoC,
decodes the UART serial stream, and requires
`PASS: cacheless SoC Thumb-2 UART Hello world`.
