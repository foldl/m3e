# QSPI flash read example

This example reads the first 16 bytes of W25Q64 through the regular indirect
QSPI controller at `0x4000_0000`. It uses the W25Q64 `6Bh` Fast Read Quad
Output instruction with a 24-bit address, eight dummy cycles, and four data
lanes. The result is collected from the QSPI RX FIFO.

The diagnostic is linked into internal RAM at `0x2000_0000`. This is the
normal arrangement for a QSPI flash utility: the CPU and its data stack cannot
require an XIP refill while the indirect controller owns the shared flash
pins.

Expected UART output:

```text
QSPI 6Bh flash[0x000000]: 00 80 00 20 81 00 01 00 C5 00 01 00 C5 00 01 00
QSPI flash read PASS
```

The default bootloader enables and verifies the W25Q64 nonvolatile QE bit
before the optional indirect `6Bh` path is used. Build the RAM image from WSL:

```sh
repo_root="$(git rev-parse --show-toplevel)"
: "${CMSIS_INCLUDE:?set CMSIS_INCLUDE to the CMSIS Include directory}"
make -C "$repo_root/sdk" \
    CMSIS_DIR="$CMSIS_INCLUDE" \
    APP_DIR="$repo_root/examples/qspi_flash_read" \
    BUILD_DIR="$repo_root/build/z7020_qspi_ram" \
    SYSCLK_HZ=20000000UL \
    LDSCRIPT=linker/m3e_zynq_ram.ld \
    OUT_STEM="$repo_root/build/z7020_qspi_ram/firmware" \
    FIRMWARE_HEX="$repo_root/build/z7020_qspi_ram/firmware.hex" \
    FIRMWARE_BYTES_HEX="$repo_root/build/z7020_qspi_ram/firmware_bytes.hex"
```

Load and start it through CMSIS-DAP:

```powershell
python .\tools\dap_run_ram.py `
    .\build\z7020_qspi_ram\firmware.bin
```
