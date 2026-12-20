# Pi 50-digit flash example

This example computes pi to 50 decimal places using Machin's formula and a
small fixed-point integer implementation. It does not require floating point
or a C library.

Expected UART output:

```text
Pi (50 decimal places): 3.14159265358979323846264338327950288419716939937510
```

Build it for the W25Q64 XIP window:

```sh
make -C sdk \
  CMSIS_DIR="$CMSIS_DIR" \
  APP_DIR="$PWD/examples/pi_50" \
  BUILD_DIR="$PWD/build/tang20k_pi50" \
  LDSCRIPT=linker/m3e_flash.ld \
  OUT_STEM="$PWD/build/tang20k_pi50/firmware" \
  FIRMWARE_HEX="$PWD/build/tang20k_pi50/firmware.hex" \
  FIRMWARE_BYTES_HEX="$PWD/build/tang20k_pi50/firmware_bytes.hex"
```

The resulting `build/tang20k_pi50/firmware.bin` can be written at XIP offset
`0x10000` with `tools/dap_program_w25q64.py`.

For Zynq-7020, build the 20 MHz XIP image:

```powershell
.\synth\z7020\build_firmware.ps1 `
    -CmsisDir "<CMSIS>\Include" `
    -Distro Ubuntu `
    -AppDir "$PWD\examples\pi_50"
```

The FPGA loads its reset vector from the bitstream-initialized boot RAM and
branches to the flash image through 3Bh dual-output XIP, so no RAM firmware
needs to be generated or downloaded.
Download `synth/z7020/impl/w25q64.bin` through the CMSIS-DAP:

```powershell
python .\tools\dap_program_w25q64.py `
    .\synth\z7020\impl\w25q64.bin `
    --target zynq7020 --frequency 500k
```

Open COM4 at 115200 baud before the final reset, or run the capture helper:

```powershell
.\synth\z7020\capture_uart.ps1 `
    -PortName COM4 `
    -ExpectedText "Pi (50 decimal places): 3.14159265358979323846264338327950288419716939937510"
```

The bootloader also accepts runtime XIP mode selection through boot RAM word
`0x00000FFC`: `1` selects 3Bh dual output and `0` selects 03h single-lane.
Use `tools/dap_set_xip_mode.py dual` or `tools/dap_set_xip_mode.py single`.
I-cache is selected independently through boot RAM word `0x00000FF8`; use
`tools/dap_set_icache.py enabled` or `tools/dap_set_icache.py disabled`.
Measured 3Bh versus 03h performance is recorded in
[`docs/PI50_PERFORMANCE.md`](../../docs/PI50_PERFORMANCE.md).
