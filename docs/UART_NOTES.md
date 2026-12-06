# APB FIFO UART

## Overview

`rtl/peripherals/m3_uart.v` is an APB UART with independent 16-byte transmit
and receive FIFOs. It implements 8N1 framing: one low start bit, eight data bits
least-significant first, and one high stop bit. The M3E-4 SoC places it at
`0xE0041000-0xE0041FFF`.

The module uses one system clock for both the APB interface and the serial
engine. There is no separate baud clock. A programmable divider derives each
serial bit interval from the system clock.

## Ports

```verilog
module m3_uart (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        psel,
    input  wire        penable,
    input  wire        pwrite,
    input  wire [31:0] paddr,
    input  wire [31:0] pwdata,
    input  wire [3:0]  pstrb,
    output wire        pready,
    output reg  [31:0] prdata,
    output wire        pslverr,

    output wire        uart_txd,
    input  wire        uart_rxd,
    output wire        uart_irq
);
```

`PADDR[11:0]` selects a register. The upper address bits are decoded by the SoC.
`PREADY` is asserted during every APB ACCESS phase. An unaligned address or an
offset above `0x014` asserts `PSLVERR`.

`uart_rxd` passes through a two-flop synchronizer before the receiver state
machine uses it. `uart_txd` is high while idle or disabled and is held as a
registered serial output during transmission.

## Register Map

All registers are 32-bit and require word-aligned APB addresses.

| Offset | Name | Access | Description |
|---:|---|---|---|
| `0x000` | `DATA` | R/W | Write low byte to push TX FIFO; read low byte and pop RX FIFO |
| `0x004` | `STATUS` | R | FIFO state, counts, and sticky error flags |
| `0x008` | `CONTROL` | R/W | UART, transmitter, and receiver enables |
| `0x00C` | `BAUDDIV` | R/W | System clocks per serial bit |
| `0x010` | `IRQ_ENABLE` | R/W | Interrupt-source enables |
| `0x014` | `IRQ_STATUS` | R/W1C | Current RX level and sticky event status |

### DATA

A write with `PSTRB[0]` pushes `PWDATA[7:0]` into the TX FIFO. If the FIFO is
full and the transmitter cannot free an entry in the same cycle, the byte is
discarded and `STATUS.TX_DROP` is set. The APB write still completes normally.

A read returns the oldest RX byte and pops it when the RX FIFO is nonempty.
Reading an empty FIFO returns zero without changing either pointer.

### STATUS

| Bits | Field | Meaning |
|---|---|---|
| `0` | `TX_FULL` | TX FIFO contains 16 bytes |
| `1` | `TX_EMPTY` | TX FIFO contains no queued bytes |
| `2` | `RX_FULL` | RX FIFO contains 16 bytes |
| `3` | `RX_EMPTY` | RX FIFO contains no complete bytes |
| `8:4` | `TX_COUNT` | TX FIFO occupancy, 0 through 16 |
| `13:9` | `RX_COUNT` | RX FIFO occupancy, 0 through 16 |
| `14` | `RX_OVERRUN` | Sticky: a valid frame was discarded because RX was full |
| `15` | `RX_FRAME_ERROR` | Sticky: a received stop bit was low |
| `16` | `TX_DROP` | Sticky: a write was discarded because TX was full |

The sticky flags are cleared by writing one to the corresponding
`IRQ_STATUS` bits.

### CONTROL

| Bit | Field | Meaning |
|---|---|---|
| `0` | `ENABLE` | Global UART enable |
| `1` | `TX_ENABLE` | Permit the transmitter to drain the TX FIFO |
| `2` | `RX_ENABLE` | Permit the receiver to detect start bits |

Software may preload the TX FIFO while the UART is disabled. Disabling the
transmitter terminates an active byte and returns `uart_txd` high. FIFO
contents are retained.

### BAUDDIV

`BAUDDIV[15:0]` is the integer number of system-clock periods in one serial bit.
It resets to 16. A value of zero is treated as one. For a system clock
`f_clk`, the baud rate is `f_clk / BAUDDIV`.

The receiver samples the start-bit center after half a bit interval and then
samples each data/stop bit one full interval later.

### IRQ_ENABLE and IRQ_STATUS

`IRQ_ENABLE` and the readable `IRQ_STATUS` use corresponding low bits:

| Bit | Source |
|---|---|
| `0` | RX FIFO is not empty (level) |
| `1` | TX FIFO became empty (sticky event) |
| `2` | RX overrun (sticky event) |
| `3` | RX framing error (sticky event) |
| `4` | TX data dropped because the FIFO was full (sticky event) |

`uart_irq` is the OR of enabled sources. Writing `IRQ_STATUS` with a one in
bits 4:1 clears those sticky sources. The RX-not-empty bit is a live level and
cannot be cleared while data remains queued.

The TX-empty event is generated when the last queued byte moves into the
serializer. `STATUS.TX_EMPTY` therefore reports FIFO occupancy, not completion
of the stop bit on the wire.

## FIFO and Serial Behavior

Both FIFOs are circular 16-entry arrays. Reads and writes can occur in the same
cycle when a full FIFO is simultaneously popped; this keeps the count exact and
avoids a false overrun/drop at the boundary.

The transmitter loads one byte into a 10-bit start/data/stop shift value. It
shifts least-significant bit first and never begins another byte until the stop
bit interval completes.

The receiver waits for a synchronized falling edge, validates the start bit at
its center, samples eight data bits, and accepts the byte only when the stop bit
is high. A low stop bit sets the frame-error event and does not enqueue the
byte.

## Test Coverage

`sim/peripherals/tb_m3_uart.v` covers:

- reset values and APB error decoding;
- PSTRB protection;
- independent serial TX framing and byte reconstruction;
- TX FIFO full, count, drop, and W1C behavior;
- 16-byte serial loopback through TX and RX;
- RX FIFO ordering, full status, and overrun;
- empty-read behavior and framing-error reporting; and
- level/event interrupt assertion and clearing.

Run the focused test with:

```bash
iverilog -g2005 -Wall -I rtl -I sim -s tb_m3_uart \
    -o /tmp/tb_m3_uart.vvp \
    sim/peripherals/tb_m3_uart.v rtl/peripherals/m3_uart.v
vvp /tmp/tb_m3_uart.vvp
```
