# AHB-Lite/AXI Quad-SPI Controller

## Overview

`rtl/peripherals/m3_qspi.v` is a self-contained AHB-Lite/AXI4 single/dual/quad
SPI controller for the M3E-4 QSPI window at
`0x40000000-0x40000FFF`. It uses either the AHB-Lite or AXI4 register adapter,
a 16-byte TX FIFO, a 16-byte RX FIFO, and an indirect command engine.

The engine accepts one transaction at a time. Before asserting `spi_cs_n`, it
validates the command and copies the requested number of bytes from the TX FIFO
into a private 16-byte transaction buffer. A malformed command therefore
produces no partial external transfer.

## Ports

The AXI4 slave ports are named `s_axi_*` and use one-bit IDs, matching
`m3_axi4_register_slave`. The external serial ports are:

```verilog
output wire       spi_sclk;
output wire       spi_cs_n;
output wire [3:0] spi_io_out;
output wire [3:0] spi_io_oe;
input  wire [3:0] spi_io_in;
output wire       qspi_irq;
```

`spi_io_oe` is one bit per lane. A one enables the corresponding
`spi_io_out` driver. It is zero on every lane during dummy and read-data
phases. Board integration owns the bidirectional pads and any electrical
requirements outside the controller.

## Register Map

All registers are 32-bit and require word-aligned accesses. AXI addresses use
bits 11:0 for register selection. Byte write strobes apply to ordinary
configuration and data-register writes.

| Offset | Name | Access | Description |
|---:|---|---|---|
| `0x000` | `CONTROL` | R/W | Enable and default/idle SPI mode |
| `0x004` | `STATUS` | R/W1C | Busy, completion, FIFO, mode, and error state |
| `0x008` | `CLOCK_DIV` | R/W | System clocks per SCLK half-period |
| `0x00C` | `COMMAND` | R/W | Transaction fields; writing with START triggers |
| `0x010` | `ADDRESS` | R/W | 32-bit command address |
| `0x014` | `LENGTH` | R/W | Data-phase byte count, 1 through 16 |
| `0x018` | `TX_DATA` | W | Low-byte write pushes the TX FIFO |
| `0x01C` | `RX_DATA` | R | Read pops the RX FIFO |
| `0x020` | `IRQ_ENABLE` | R/W | DONE and COMMAND_ERROR interrupt enables |
| `0x024` | `IRQ_STATUS` | R/W1C | Sticky interrupt-event status |

An unaligned or unmapped address returns `reg_error`, which becomes AXI
`SLVERR`. The shared AXI adapter rejects unaligned accesses before issuing a
`reg_req`.

### CONTROL

| Bits | Field | Meaning |
|---|---|---|
| `0` | `ENABLE` | Permit a COMMAND transaction to launch |
| `17:16` | `SPI_MODE` | Mode 0 through 3 used for idle SCLK and reported in STATUS |
| `24` | `SPI_4WIRE` | Standard SPI mode: IO0 is MOSI and IO1 is MISO |
| others | Reserved | Read as zero |

CONTROL resets to zero. The active transaction uses the SPI mode supplied in
COMMAND; CONTROL mode defines the idle SCLK polarity between transactions and
the value reported by STATUS.

### STATUS

| Bits | Field | Meaning |
|---|---|---|
| `0` | `BUSY` | Command validation, FIFO preload, or serial transfer active |
| `1` | `DONE` | Sticky completion; write one to clear |
| `2` | `TX_EMPTY` | TX FIFO count is zero |
| `3` | `TX_FULL` | TX FIFO count is 16 |
| `4` | `RX_EMPTY` | RX FIFO count is zero |
| `5` | `RX_FULL` | RX FIFO count is 16 |
| `6` | `COMMAND_ERROR` | Sticky invalid-command status; write one to clear |
| `11:8` | `TX_COUNT` | Low four bits of the five-bit TX occupancy |
| `15:12` | `RX_COUNT` | Low four bits of the five-bit RX occupancy |
| `23:16` | `SPI_MODE` | Mirrors CONTROL bits 23:16 |
| `24` | `SPI_4WIRE` | Mirrors CONTROL bit 24 |

The count fields are four bits wide, so a full 16-entry FIFO reports count zero
in the field while its corresponding FULL bit is one. It also reports
not-empty. This preserves the specified field width without losing the
distinction between empty and full.

Writing STATUS with bit 1 or bit 6 set clears the corresponding sticky status.
Events generated in the same cycle take precedence over a software clear.

### CLOCK_DIV

`CLOCK_DIV[31:0]` is the number of `clk` periods in each SCLK high and low
half-period. Zero is treated as one. The complete SCLK period is therefore
`2 * max(CLOCK_DIV, 1)` system clocks. A first setup interval precedes the
first SCLK edge.

### COMMAND

Writing COMMAND updates the captured command fields. A transaction launches
only when the write also sets bit 0 and the command is enabled and valid.
START reads back as zero. Each transfer consists of one command byte, four
address bytes, the requested dummy SCLK cycles, then the data phase.

```text
31            24 23   22 21   20 19   18 17   16 15            8 7  2 1  0
+----------------+-------+-------+-------+-------+----------------+----+---+
| DUMMY_CYCLES   | MODE  | DATA  | ADDR  | CMD   | OPCODE         | 0  | RD|ST |
+----------------+-------+-------+-------+-------+----------------+----+---+
```

| Bits | Field | Encoding |
|---|---|---|
| `0` | `START` | One triggers, then reads as zero |
| `1` | `READ_DATA` | Zero transmits buffered TX data; one captures RX data |
| `7:2` | Reserved | Zero |
| `15:8` | `OPCODE` | Command byte, MSB first |
| `17:16` | `CMD_LANES` | 0=1 lane, 1=2 lanes, 2=4 lanes, 3=illegal |
| `19:18` | `ADDR_LANES` | 0=1 lane, 1=2 lanes, 2=4 lanes, 3=illegal |
| `21:20` | `DATA_LANES` | 0=1 lane, 1=2 lanes, 2=4 lanes, 3=illegal |
| `23:22` | `SPI_MODE` | Mode 0 through 3, where bit 23 is CPOL and bit 22 is CPHA |
| `31:24` | `DUMMY_CYCLES` | Number of complete SCLK cycles with all lanes input |

For example, a mode-3 quad read of four bytes with opcode `0xEB`, 32-bit
address `0x89ABCDEF`, and four dummy cycles is:

```text
COMMAND = 0x04EAEB03
ADDRESS = 0x89ABCDEF
LENGTH  = 0x00000004
```

A transaction is rejected with COMMAND_ERROR when:

- CONTROL.ENABLE is zero or another transaction is active;
- LENGTH is outside 1 through 16;
- any command/address/data lane field is the illegal code 3;
- the TX FIFO contains fewer than LENGTH bytes;
- a read transaction does not have LENGTH free RX FIFO entries.

No opcode value is reserved or interpreted. Address bytes and data bytes are
always transferred most-significant byte first.

### ADDRESS and LENGTH

ADDRESS and LENGTH are sampled when a valid COMMAND launches, so changing
either register during an active transfer does not alter that transfer.
LENGTH is validated as a full 32-bit value before its low five bits are used.

### TX_DATA and RX_DATA

A write to TX_DATA with `WSTRB[0]` asserted pushes `WDATA[7:0]` when the FIFO
is not full. Other byte strobes do not push data. A write while full is ignored
and leaves TX_FULL set. Reading TX_DATA always returns zero and does not change
the FIFO.

Reading RX_DATA returns the oldest byte and pops it. Reading an empty RX FIFO
returns zero and does not move either pointer. STATUS or other normal register
reads never pop the RX FIFO.

### IRQ_ENABLE and IRQ_STATUS

| Bit | IRQ_ENABLE source | IRQ_STATUS meaning |
|---|---|---|
| `0` | Enable DONE | Sticky sequence-complete event |
| `1` | Enable COMMAND_ERROR | Sticky rejected-command event |

`qspi_irq = |(IRQ_ENABLE[1:0] & IRQ_STATUS[1:0])`. Writing one to an
IRQ_STATUS bit clears that event. STATUS.DONE and STATUS.COMMAND_ERROR are
independent sticky copies, so software clears them through STATUS W1C.

## Lane and Clock Behavior

SPI modes follow the standard CPOL/CPHA mapping:

| Mode | CPOL | CPHA | Idle SCLK | Sample edge |
|---:|---:|---:|---:|---|
| 0 | 0 | 0 | Low | Rising |
| 1 | 0 | 1 | Low | Falling |
| 2 | 1 | 0 | High | Falling |
| 3 | 1 | 1 | High | Rising |

Within one SCLK cycle, IO0 carries the first and most-significant serial bit.
For dual transfers the next bit is on IO1. For quad transfers IO1, IO2, and IO3
carry subsequent less-significant bits. This applies to opcode, address, TX
data, and RX reconstruction.

When `CONTROL.SPI_4WIRE=1`, command, address, and data lane fields must all be
single-lane. IO0 remains an output for MOSI, while IO1 becomes the dedicated
MISO input. The master keeps IO0 enabled for the full serial frame, including
read-data and dummy phases, and never drives IO1. This mode supports
conventional 4-wire SPI devices on the Tang QSPI header:

| Signal | Tang pin | Controller lane |
|---|---|---|
| SCLK | T6 | `spi_sclk` |
| CS_n | T7 | `spi_cs_n` |
| MOSI | P6 | IO0 output |
| MISO | R8 | IO1 input |

The command engine has readable `ST_SETUP`, `ST_LEAD`, and `ST_TRAIL` clocking
states in addition to load/start states. It captures at the selected CPHA edge
and advances output data on the opposite edge where required. CS stays low from
the first opcode setup through the end of the final data byte and is deasserted
when DONE is recorded.

## Test Coverage

`sim/peripherals/tb_m3_qspi.v` drives the controller through AXI and connects a
tri-state behavioral serial target. It checks:

- reset, mapped-read, empty-read, unmapped, and unaligned behavior;
- FIFO full/empty levels, full-write rejection, order, and count readback;
- single, dual, quad, and mixed-width command/address/data phases;
- all four SPI modes and divider values 0, 1, 2, and 3;
- opcode/address MSB-first decode, dummy cycles, CS framing, and lane OE;
- TX lane output decode and RX lane reconstruction/order;
- DONE and COMMAND_ERROR sticky status, IRQ enables, and W1C;
- invalid length and illegal lanes with no CS or SCLK activity.

Run the focused test with:

```bash
iverilog -g2005 -Wall -I rtl -I sim -s tb_m3_qspi \
    -o /tmp/tb_m3_qspi.vvp \
    sim/peripherals/tb_m3_qspi.v rtl/peripherals/m3_qspi.v \
    rtl/bus/m3_axi4_register_slave.v
vvp /tmp/tb_m3_qspi.vvp
```

## Remaining Limitations

- One transaction is supported at a time; a COMMAND with START while BUSY is a
  COMMAND_ERROR.
- Every command always includes the fixed four-byte address phase. Variable
  address lengths and address-free commands require a future register field.
- There is no opcode whitelist, execute-in-place mode, flash program/erase
  state machine, or automatic polling. Software composes operations using
  indirect FIFO transactions.
- Changing CONTROL.ENABLE during a transfer does not abort it. The accepted
  command, address, length, mode, and TX data are snapshots.
- The external `spi_io_in` lanes are sampled directly at the selected SPI edge
  and are not passed through a synchronizer. Board integration must account for
  pad and QSPI-device round-trip timing.
- The four-bit STATUS count fields encode a full 16-entry FIFO as zero plus the
  corresponding FULL flag, as required by the specified field widths.
