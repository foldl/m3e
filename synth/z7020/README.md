# Zynq-7020 FPGA Build

This project targets `xc7z020clg484-2` and instantiates the M3E Cortex-M3 SoC
in programmable logic. The Zynq processing system is not used.

## Board interfaces

| Signal | FPGA pin | Function |
|---|---|---|
| `clk` | M19 | 40 MHz board clock input |
| `reset_n` | G21 | Active-low board reset, pull-up enabled |
| `uart_txd` | H15 | UART TX |
| `uart_rxd` | J15 | UART RX |
| `spi_sclk` | K19 | QSPI/SPI clock |
| `spi_cs_n` | R20 | QSPI chip select |
| `spi_io[0]` | N20 | QSPI IO0 / SPI MOSI |
| `spi_io[1]` | G20 | QSPI IO1 / SPI MISO |
| `spi_io[2]` | H20 | QSPI IO2 |
| `spi_io[3]` | J20 | QSPI IO3 |
| `swclk` | R21 | SWD clock |
| `swdio` | P21 | SWD bidirectional data |

The logic-analyzer channels are wired to those W25Q64 and SWD nets, not to
extra FPGA debug outputs. The old P21/R21/R20/G20/H20/J20/K19/N20 `debug`
assignment was removed because it collided with the actual QSPI and SWD pins.

The GPIO controller remains in the SoC. Its pads are not brought to FPGA pins
because no board GPIO pin map was supplied.

## Clocks and reset

M19 is constrained as a 40 MHz input. A fabric divide-by-two stage supplies a
20 MHz `clk_sys` through a global clock buffer. The 40 MHz configuration does
not close timing; the 20 MHz configuration has positive implementation slack.

The external reset is active low on G21. Its assertion is asynchronous, and a
two-stage synchronizer holds the SoC in reset for eight system clocks after
each synchronized release.

## Memory and firmware

The Zynq build uses the same `cortex_m3_soc_ahb` integration and AHB-Lite
CPU/memory profile as the verified Tang-20K flash design. It enables the
instruction cache, debug unit, UART, QSPI, W25Q64 XIP/programming engine, and
GPIO controller. The data cache is compiled out: it is not needed for the
flash-download path and the instruction-cache-only configuration is the one
already proven with DAP programming on Tang-20K. The AHB profile is required
because both QSPI registers and the XIP window are decoded in that fabric.

`CACHE_FLASH_ONLY=1` restricts instruction caching to the flash XIP window.
The boot RAM at `0x0000_0000` and system RAM at `0x2000_0000` execute directly
through the AHB fabric without instruction-cache allocation. Their small
capacity does not justify caching, while bypassing avoids stale boot RAM
instructions after a DAP write. With the data cache disabled as well, both RAM
regions are unconditionally coherent with debugger writes.

`m3_w25q64_ahb` places the complete 8 MiB flash at
`0x0001_0000-0x0080_FFFF` behind the instruction cache. The existing indirect
QSPI register window remains at `0x4000_0000`. The Zynq system clock is
20 MHz and `FLASH_CLOCK_DIV=26` produces a 385 kHz SCLK, well within the
W25Q64FV's 104 MHz limit. Flash management uses single-lane WREN, Page
Program, and status polling. Every XIP line fill is routed through the
dedicated `m3_w25q64_line_reader`, which defaults to `3Bh` Fast Read Dual
Output over IO0-IO1. Its header is single-lane, eight dummy clocks follow the
24-bit address, and each returned byte takes four SCLK cycles. The bootloader
can select `03h` single-lane mode through QSPI `XIP_MODE[0]` without rebuilding
the FPGA.

The routed Zynq-7020 profile fits comfortably: 12,871 total LUTs (12,783 logic
and 88 distributed RAM), 7,722 flip-flops, 18 RAMB36 plus one RAMB18, and four
DSP48 blocks. The instruction cache accounts for 743 LUTs, the W25Q64 engine
for 1,125 LUTs, and the writable 4 KiB boot RAM for 73 LUTs and two RAMB36
tiles. Post-route setup slack is +12.854 ns at the 20 MHz system clock.
The ICache and XIP engine therefore remain enabled.

The vendor-neutral AHB wrapper in
`rtl/memory/m3_ahb_lite_dual_port_ram.v` uses the Zynq-specific backend in
`src/m3_ahb_ram_storage_xpm.v`. That backend provides the same two 32 KiB
Xilinx XPM simple-dual-port bank arrangement as the previous Zynq RAM: one
for instruction fetch and one for data. Data writes are mirrored so the
instruction port observes self-modifying code. Both banks power up cleared;
they are linked only at `0x2000_0000-0x2000_7FFF` and are not initialized with
boot firmware.

The 4 KiB boot region at `0x0000_0000-0x0000_0FFF` is physically RAM
(`src/m3e_zynq_boot_ram.v`), initialized during FPGA configuration from
`src/bootloader.mem`. Its reset vector loads SP `0x2000_8000` and starts the
default bootloader. The bootloader sends an eight-clock all-high frame to
leave any retained continuous-read state, prepares QE for the optional
indirect quad-read path, applies boot RAM word `0x0000_0FFC` to QSPI
`XIP_MODE[0]` (`1` = 3Bh dual, `0` = 03h single), loads the application SP and
reset handler from `0x0001_0000` through that XIP mode, relocates VTOR, enables
ICache (`CCR.IC`) when boot RAM word `0x0000_0FF8` is `1` (default; `0`
bypasses it), executes DSB/ISB, and branches to flash. Use
`tools/dap_set_xip_mode.py dual|single` to update the word and reset without
reprogramming the FPGA, and `tools/dap_set_icache.py enabled|disabled` for the
instruction-cache policy. Measured performance is in
[`docs/PI50_PERFORMANCE.md`](../../docs/PI50_PERFORMANCE.md).

Unlike the former read-only ROM, the data AHB port accepts writes and mirrors
them into the instruction bank. A CMSIS-DAP probe can therefore replace the
bootloader in place while debugging. The replacement survives core resets and
is discarded when the FPGA is reconfigured. A processor reset generated by
`AIRCR.SYSRESETREQ` or `AIRCR.VECTRESET` clears the instruction cache, optional
data cache, and W25Q64 XIP line caches without clearing boot RAM. The updated
bootloader is therefore fetched from its first instruction after a debugger
reset; the board-level `G21` reset clears the same cache state. Instructions
are executable from the same memory, while out-of-range accesses and
instruction-port writes return an AHB error. The firmware builder compiles
`examples/flash_boot/boot.S`, creates `src/bootloader.mem`, and keeps a
DAP-loadable `impl/bootloader.bin`.

The portable AHB backend in `rtl/memory/m3_ahb_ram_storage_portable.v`
remains available for simulation. No Xilinx-specific code is present under
the upstream `rtl/` directory.

## Build firmware

The Zynq application uses a 20 MHz compile-time clock value. The SDK default
and the Tang-20K build script remain separate.

```powershell
$env:CMSIS_DIR = "<CMSIS>\Include"
.\synth\z7020\build_firmware.ps1
```

The script runs the SDK Makefile in WSL, like the Tang-20K builder. It
regenerates `src/bootloader.mem`, builds the XIP application at `0x0001_0000`,
and writes `impl/w25q64.bin` plus the DAP-loadable `impl/bootloader.bin`.
Changing the application does not change the FPGA bitstream. Editing `boot.S`
and rebuilding the bitstream is necessary when changing the power-on default;
an already configured FPGA accepts a debug bootloader through DAP. Use
`-AppDir` to select another SDK application. For example:

```powershell
.\synth\z7020\build_firmware.ps1 `
    -CmsisDir "<CMSIS>\Include" `
    -AppDir "$PWD\examples\pi_50"
```

Use `-Distro`, `-CmsisDir`, or `-SysclkHz` to override the Ubuntu default,
CMSIS location, or 20 MHz default.

## Verify and synthesize

Run Vivado outside the Codex filesystem sandbox on Windows:

```powershell
vivado -mode batch -nojournal -nolog `
    -source synth\z7020\verify.tcl
vivado -mode batch -nojournal -nolog `
    -source synth\z7020\build.tcl
```

`build.tcl` sets `general.maxThreads` to 16. Override it with the
`M3E_VIVADO_JOBS` environment variable if needed.

`verify.tcl` also runs `tb_m3_zynq_boot_ram`, which checks initialization and
DAP-style writes through both AHB views, and `tb_m3_boot_flash`, which executes
the compiled bootloader on the M3 core and checks Flash preparation, the XIP
vector, VTOR, ICache, and the branch into Flash.

### Verify 3Bh on the logic analyzer

The standalone XIP test emits repeating four-line diagnostic bursts. Wire the
SLogic channels as listed in `AGENTS.md` (`D1=IO0`, `D2=SCK`, `D3=IO3`,
`D5=IO2`, `D6=IO1`, `D7=CS_n`), then capture after the FPGA is configured:

```powershell
python "$env:SIGROK_SKILL\scripts\slogic.py" -- `
    --driver sipeed-slogic-analyzer `
    --config "logic_channels=16:samplerate=20m:voltage_threshold=1.7-1.7:pattern=Normal" `
    --channels D1,D2,D3,D5,D6,D7 --samples 200000 `
    -o synth\z7020\impl\dual_xip_3b_la.sr -O srzip

python .\tools\analyze_w25q64_3b_capture.py `
    .\synth\z7020\impl\dual_xip_3b_la.sr `
    --image .\synth\z7020\impl\w25q64.bin `
    --output .\synth\z7020\impl\dual_xip_3b_la.decode.txt
```

`SIGROK_SKILL` is the path containing the `sigrok-cli-slogic` skill. A passing
capture must report five or more `3Bh` frames, 104 clocks per 16-byte frame
(8 opcode + 24 address + 8 dummy + 64 dual-data clocks), both IO0 and IO1
observed carrying data, CS framing active, and every payload matching
`w25q64.bin`. IO2 and IO3 must stay high throughout the dual-data phase;
releasing them lets `/HOLD` pause the flash mid-frame. The verified saved
capture is `impl/xip_3b_final.sr` with its decode in
`impl/xip_3b_final.decode.txt`; all 96 captured frames match the 1,752-byte
Pi-50 image.

For bring-up isolation, `test_qspi_harness_03.tcl` builds a standalone
single-lane verifier that repeatedly issues `03h` over the same six pins.
Decode its saved capture with `tools/analyze_w25q64_03_capture.py`; a healthy
harness shows CS framing, 160 clocks per 16-byte read, and IO1 payload data
matching the programmed image.

The build writes:

- `synth/z7020/m3e_zynq_top.bit`
- `synth/z7020/m3e_zynq_top.bin`
- `synth/z7020/post_route.dcp`
- `synth/z7020/reports/implementation_utilization.rpt`
- `synth/z7020/reports/implementation_timing_summary.rpt`
- `synth/z7020/reports/implementation_drc.rpt`

## Program volatile FPGA RAM

`program.tcl` uses the JTAG cable to configure the FPGA's volatile
configuration RAM. It does not write QSPI flash.

```powershell
vivado -mode batch -nojournal -nolog `
    -source program.tcl
```

## Download an application through CMSIS-DAP

The DAP download path reuses the Tang-20K W25Q64 engine and
`tools/dap_program_w25q64.py`. The FPGA must first contain a bitstream with
the initialized boot RAM; no RAM image is loaded by the Flash programmer. Keep
G21 high and connect the CMSIS-DAP probe to SWCLK R21, SWDIO P21, and GND.

Install the host dependency once:

```powershell
python -m pip install pyocd
```

Program and verify the XIP application:

```powershell
python .\tools\dap_program_w25q64.py `
    .\synth\z7020\impl\w25q64.bin `
    --target zynq7020 --frequency 500k
```

The tool first lets the default bootloader prepare the flash, then resets the
core, identifies the flash as JEDEC `EF4017`, erases the sectors occupied by
the image, programs 256-byte pages, verifies through the 3Bh XIP path, and
resets into the application.
`--no-erase`, `--no-verify`, `--no-run`, and `--probe` retain the same
behavior as the Tang flow. With `--no-run`, the target remains halted after
verification.

### Update the bootloader through DAP

The boot region is RAM, so a debugging iteration can replace it without
rerunning Vivado:

```powershell
python .\tools\dap_load_bootloader.py `
    .\synth\z7020\impl\bootloader.bin --frequency 500k
```

The tool resets and halts the core, writes at `0x0000_0000`, verifies each
word, and resets to run the replacement. Use `--no-run` to leave it halted.
This update is volatile: reconfiguring the FPGA restores `bootloader.mem` from
the bitstream.

### Read flash through the indirect QSPI controller

`m3e_qspi_flash_init()` and `m3e_qspi_flash_read()` in the SDK issue a W25Q64
`6Bh` Fast Read Quad Output through the normal QSPI register interface. The
controller now supports 0-4 address bytes and a W25Q-compatible multi-lane bit
order; read-only commands require RX capacity but no TX FIFO data.

The worked example is
[`examples/qspi_flash_read`](../../examples/qspi_flash_read/README.md). It is
linked into internal RAM and started with `tools/dap_run_ram.py`, so QSPI
ownership is not competing with an XIP instruction refill. The verified UART
result is:

```text
QSPI 6Bh flash[0x000000]: 00 80 00 20 81 00 01 00 C5 00 01 00 C5 00 01 00
QSPI flash read PASS
```

## Verify UART

Start the capture, then run the programming command while the capture waits.
The firmware prints only once after each configuration:

```powershell
.\synth\z7020\capture_uart.ps1 `
    -PortName "<serial-port>" -BaudRate 115200 -TimeoutSeconds 30
```

The expected output is exactly:

```text
Hello world
```
