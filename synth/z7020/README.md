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

The Zynq build uses the same AHB-Lite CPU/memory profile as the verified
Tang-20K flash design. It enables the instruction cache, debug unit, UART,
QSPI, W25Q64 XIP/programming engine, and GPIO controller. The data cache is
compiled out: it is not needed for the flash-download path and the
instruction-cache-only configuration is the one already proven with DAP
programming on Tang-20K. The AHB profile is required because both QSPI
registers and the XIP window are decoded in that fabric.

`m3_w25q64_ahb` places the complete 8 MiB flash at
`0x0001_0000-0x0080_FFFF` behind the instruction cache. The existing indirect
QSPI register window remains at `0x4000_0000`. The Zynq system clock is
20 MHz and `FLASH_CLOCK_DIV=2` produces a 5 MHz SCLK, well within the
W25Q64FV's 104 MHz limit. The engine uses the same single-lane WREN, Page
Program, status polling, and 6Bh quad-output read implementation as the
working Tang-20K design.

The routed Zynq-7020 profile fits comfortably: 12,743 LUTs (about 24% of the
device), 7,554 flip-flops, 16 RAMB36 plus one RAMB18, and four DSP48 blocks.
The instruction cache accounts for about 1,022 LUTs and the W25Q64 engine for
989 LUTs. Post-route setup slack is +14.969 ns at the 20 MHz system clock. The
ICache and XIP engine therefore remain enabled.

The vendor-neutral AHB wrapper in
`rtl/memory/m3_ahb_lite_dual_port_ram.v` uses the Zynq-specific backend in
`src/m3_ahb_ram_storage_xpm.v`. That backend provides the same two 32 KiB
Xilinx XPM simple-dual-port bank arrangement as the previous Zynq RAM: one
for instruction fetch and one for data. Data writes are mirrored so the
instruction port observes self-modifying code. Each bank initializes from
`src/firmware.mem`.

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

The script runs the SDK Makefile in WSL, like the Tang-20K builder. It builds
the XIP application and replaces `src/firmware.mem` with the RAM boot stub
that resets at address zero, enables ICache, and branches to the application
at `0x0001_0000`. It also writes the DAP image to
`impl/w25q64.bin`. Use `-AppDir` to select another SDK application. For
example:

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
    -source synth\z7020\verify_ram.tcl
vivado -mode batch -nojournal -nolog `
    -source synth\z7020\verify_hello.tcl
vivado -mode batch -nojournal -nolog `
    -source synth\z7020\build.tcl
```

`build.tcl` sets `general.maxThreads` to 16. Override it with the
`M3E_VIVADO_JOBS` environment variable if needed.

The build writes:

- `m3e_zynq_top.bit`
- `m3e_zynq_top.bin`
- `post_route.dcp`
- `reports/implementation_utilization.rpt`
- `reports/implementation_timing_summary.rpt`
- `reports/implementation_drc.rpt`

## Program volatile FPGA RAM

`program.tcl` uses the JTAG cable to configure the FPGA's volatile
configuration RAM. It does not write QSPI flash.

```powershell
vivado -mode batch -nojournal -nolog `
    -source program.tcl
```

## Download an application through CMSIS-DAP

The DAP download path reuses the Tang-20K W25Q64 engine and
`tools/dap_program_w25q64.py`. The FPGA must first contain a bitstream whose
RAM boot image was generated by `build_firmware.ps1`. Keep G21 high and
connect the CMSIS-DAP probe to SWCLK R21, SWDIO P21, and GND.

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

The tool resets the core to the RAM boot stub, identifies the flash as
JEDEC `EF4017`, enables the nonvolatile QE bit, erases the sectors occupied by
the image, programs 256-byte pages, verifies through the quad XIP path, and
resets into the application. `--no-erase`, `--no-verify`, `--no-run`, and
`--probe` retain the same behavior as the Tang flow. With `--no-run`, the
target remains halted after verification.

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
