# M3E C SDK

This directory contains the reusable bare-metal software layer for the M3E
Cortex-M3 SoC:

- GNU Arm Cortex-M3 startup and vector table
- CMSIS-Core device configuration and core access
- `SystemInit` and `SystemCoreClock`
- UART initialization and blocking write helpers
- QSPI/4-wire SPI initialization and blocking transfer helpers
- A freestanding linker script and deterministic firmware-image conversion

The example application lives outside the common SDK tree in
`examples/hello_world`.

The Tang-20K default is a 13.5 MHz system clock derived from the 27 MHz board
oscillator. Builds that target another SoC clock must override `SYSCLK_HZ`.

## Requirements

- `arm-none-eabi-gcc`, `arm-none-eabi-objcopy`, and `arm-none-eabi-size`
- GNU Make
- Python 3
- A CMSIS `Include` directory containing `core_cm3.h`,
  `core_cmInstr.h`, and `core_cmFunc.h`

Set `CMSIS_DIR` in the environment or pass it on the Make command line. The SDK
does not embed a machine-specific CMSIS path.

## Build

From the repository root:

```bash
make -C sdk CMSIS_DIR="$CMSIS_DIR"
```

By default this builds `examples/hello_world` into `build/hello_world/`.
The build produces an ELF file, raw binary, word-oriented FPGA image, and
byte-oriented simulation image.

`m3e/spi.h` configures the Tang QSPI controller for conventional 4-wire SPI
mode (`CONTROL.SPI_4WIRE=1`) and provides an opcode/address/data transfer API.
The same controller remains capable of single/dual/quad QSPI transfers when
that mode is not selected.

Use `APP_DIR` and `OUT_STEM` to build another application or select a different
output location.

## Memory contract

The included linker script targets the 32 KiB physical RAM used by the Tang-20K
board top. Code and the `.data` load image occupy the low 16 KiB. Runtime
`.data` and `.bss` use the architectural SRAM alias at `0x20004000`; the
hardware maps that window onto the upper 16 KiB of physical RAM. The initial
stack pointer is `0x20008000`, with the top 2 KiB reserved for the stack.

The reset vector is at address zero and the reset handler is entered in Thumb
state. Startup copies initialized data from its low load address to the SRAM
VMA, zeroes BSS, and then calls `SystemInit` and `main`. This keeps the C
runtime contract independent of whether the loader writes RAM directly or
copies the image from another nonvolatile memory.
