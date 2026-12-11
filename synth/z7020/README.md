# Zynq-7020 FPGA Build

This project targets `xc7z020clg484-2` and instantiates the M3E Cortex-M3 SoC
in programmable logic. The Zynq processing system is not used.

## Board interfaces

| Signal | FPGA pin | Function |
|---|---|---|
| `clk` | M19 | 40 MHz board clock input |
| `uart_txd` | H15 | UART TX |
| `uart_rxd` | J15 | UART RX |
| `spi_sclk` | G21 | QSPI clock |
| `spi_cs_n` | J21 | QSPI chip select |
| `spi_io[0]` | M21 | QSPI IO0 / SPI MOSI |
| `spi_io[1]` | H22 | QSPI IO1 / SPI MISO |
| `spi_io[2]` | J22 | QSPI IO2 |
| `spi_io[3]` | K21 | QSPI IO3 |
| `swclk` | M22 | SWD clock |
| `swdio` | N22 | SWD bidirectional data |

The logic-analyzer pins expose the low eight program-counter bits:

| Analyzer input | FPGA pin | `debug` bit |
|---|---|---|
| D7 | P21 | `debug[7]` |
| D6 | R21 | `debug[6]` |
| D5 | R20 | `debug[5]` |
| D4 | G20 | `debug[4]` |
| D3 | H20 | `debug[3]` |
| D2 | J20 | `debug[2]` |
| D1 | K19 | `debug[1]` |
| D0 | N20 | `debug[0]` |

The GPIO controller remains in the SoC. Its pads are not brought to FPGA pins
because no board GPIO pin map was supplied.

## Clocks and reset

M19 is constrained as a 40 MHz input. A fabric divide-by-two stage supplies a
20 MHz `clk_sys` through a global clock buffer. The 40 MHz configuration does
not close timing; the 20 MHz configuration has positive implementation slack.

There is no external reset pin in the supplied board interface. A power-on
counter releases the SoC after eight system clocks.

## Memory and firmware

The Zynq build enables the instruction cache, data cache, debug unit, UART,
QSPI, and GPIO controller. The vendor-neutral AXI wrapper in
`rtl/memory/m3_axi_dual_port_ram.v` uses the Zynq-specific backend in
`src/m3_axi_ram_storage_xpm.v`. That backend uses two 32 KiB Xilinx XPM
simple-dual-port banks: one for instruction fetch and one for data. Data
writes are mirrored so the instruction port observes self-modifying code. Each
bank initializes from `src/firmware.mem`.

The portable backend in `rtl/memory/m3_axi_ram_storage_portable.v` remains
available for Tang and simulation. No Xilinx-specific code is present under
the upstream `rtl/` directory.

## Build firmware

The Zynq application uses a 20 MHz compile-time clock value. The SDK's Tang
build remains at 27 MHz.

```powershell
$env:CMSIS_DIR = "<CMSIS>\Include"
.\synth\z7020\build_firmware.ps1
```

The script runs the SDK Makefile in WSL, like the Tang-20K builder. It does not
contain local CMSIS or Arm toolchain paths. Use `-Distro`, `-CmsisDir`, or
`-SysclkHz` to override the Ubuntu default, CMSIS location, or 20 MHz default.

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
