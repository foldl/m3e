# DAP RAM-run test

This image verifies that CMSIS-DAP can write a new application into Tang-20K
RAM and launch it without regenerating the FPGA bitstream.

The program writes these words at `0x20007000`:

| Offset | Value |
|---|---|
| `0x00` | `0xD00DFEED` execution marker |
| `0x04` | `0xA5C35A3C` initialized-data marker |
| `0x08` | `0x00000000` zero-BSS marker |
| `0x0C` | continuously incrementing loop counter |

It also prints `DAP RAM RUN` on the 115200-baud application UART.

Build from WSL:

```bash
repo_root="$(git rev-parse --show-toplevel)"
: "${CMSIS_INCLUDE:?set CMSIS_INCLUDE to the CMSIS Include directory}"
make -C "$repo_root/sdk" \
    CMSIS_DIR="$CMSIS_INCLUDE" \
    BUILD_DIR="$repo_root/build/dap_ram_run" \
    APP_DIR="$repo_root/examples/dap_ram_run" \
    OUT_STEM="$repo_root/build/dap_ram_run/firmware" \
    FIRMWARE_HEX="$repo_root/build/dap_ram_run/firmware.hex" \
    FIRMWARE_BYTES_HEX="$repo_root/build/dap_ram_run/firmware_bytes.hex"
```

The verified launch sequence halts the core, writes the binary through the
CMSIS-DAP AHB-AP to the RAM alias at `0x20000000`, and resets into its vector
table.

```powershell
python -m pyocd commander -u "<probe-uid>" -t cortex_m -f 500k -M attach `
    -c "halt" `
    -c "loadmem 0x20000000 ./build/dap_ram_run/firmware.bin" `
    -c "reset halt" `
    -c "go"
```

Both the default `SYSRESETREQ` reset and `reset halt sw_core` (`VECTRESET`)
reload MSP from `0x20000000` and PC from `0x20000004`.

Verify the result words:

```powershell
python -m pyocd commander -u "<probe-uid>" -t cortex_m -f 500k -M attach `
    -c "halt" -c "read32 0x20007000 16" -c "go"
```
