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
