# AXI 32-Pad GPIO

## Overview

`rtl/peripherals/m3_gpio.v` provides 32 bidirectional pads on the data AXI4
bus. The M3E-4 SoC maps it to `0x40001000-0x40001FFF`.

The module instantiates `m3_axi4_register_slave`, which accepts one-beat,
32-bit INCR transactions with one-bit ID zero. After the AXI handshake, each
register access completes through the held `reg_*` request interface in one
system-clock cycle. No peripheral wait state is added.

## Ports

The AXI4 port follows the common `s_axi_*` naming used by the QSPI and register
slave modules. The board-facing ports are:

```verilog
inout  wire [31:0] gpio_pad;
output wire        gpio_irq;
```

Each pad is driven when its `DIR` bit is one and is high-impedance otherwise.
`IN` always reports the raw `gpio_pad` value. Board integration is responsible
for pull resistors and any synchronization required by asynchronous input
sources.

## Register Map

| Offset | Name | Access | Description |
|---:|---|---|---|
| `0x000` | `DIR` | R/W | One enables the corresponding output driver |
| `0x004` | `OUT` | R/W | Output-data register |
| `0x008` | `IN` | R | Raw pad input |
| `0x00C` | `SET` | R/W | Writing ones sets output bits |
| `0x010` | `CLR` | R/W | Writing ones clears output bits |
| `0x014` | `TOGGLE` | R/W | Writing ones toggles output bits |
| `0x018` | `INT_ENABLE` | R/W | Enables latched edge status in `gpio_irq` |
| `0x01C` | `INT_RISE` | R/W | Enables rising-edge detection |
| `0x020` | `INT_FALL` | R/W | Enables falling-edge detection |
| `0x024` | `INT_STATUS` | R/W1C | Latched edge status |

Reads of `SET`, `CLR`, and `TOGGLE` return the current `OUT` value.

## Write Strobes

`DIR`, `OUT`, and the interrupt-configuration registers merge bytes selected by
`WSTRB`. Atomic operations use the same byte mask:

```text
SET:    OUT <= OUT | (WDATA & write_mask)
CLR:    OUT <= OUT & ~(WDATA & write_mask)
TOGGLE: OUT <= OUT ^ (WDATA & write_mask)
```

An access therefore changes each bit at most once, including when its request
is held stable across a bus stall.

## Interrupts

The GPIO samples the raw pad vector each system clock. Rising and falling
events enabled by `INT_RISE` and `INT_FALL` are ORed into `INT_STATUS`.
`gpio_irq` is:

```text
|(INT_STATUS & INT_ENABLE)
```

Writing one to an `INT_STATUS` bit clears that sticky bit. An edge detected in
the same cycle remains set.

## Test Coverage

`sim/peripherals/tb_m3_gpio.v` checks reset values, pad tri-state behavior,
ordinary and atomic writes with byte strobes, raw input, rising/falling edge
status, interrupt masking, write-one-to-clear, and unmapped-address errors.

Run the focused test with:

```bash
iverilog -g2005 -Wall -I rtl -I sim -s tb_m3_gpio \
    -o /tmp/tb_m3_gpio.vvp \
    sim/peripherals/tb_m3_gpio.v rtl/peripherals/m3_gpio.v \
    rtl/bus/m3_axi4_register_slave.v
vvp /tmp/tb_m3_gpio.vvp
```
