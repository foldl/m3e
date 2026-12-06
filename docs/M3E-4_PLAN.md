# M3E-4 Plan: Integrated Peripherals

## Objective

M3E-4 adds three reusable, memory-mapped peripherals to the educational SoC:

1. an APB UART with independent transmit and receive FIFOs;
2. a configurable single/dual/quad SPI controller on the data AXI bus for
   general SPI devices and QSPI flash command sequences; and
3. a 32-pad GPIO controller on the data AXI bus for low-latency register
   access.

The peripherals are synthesizable Verilog-2005, use the existing single-clock
SoC reset domain, and do not add vendor-specific FPGA primitives.

## Address Map

All register accesses are aligned 32-bit words. Byte write strobes select the
bytes updated by ordinary control registers.

| Base address | Size | Peripheral | Bus |
|---|---:|---|---|
| `0x4000_0000` | 4 KiB | QSPI controller | Data AXI4 |
| `0x4000_1000` | 4 KiB | GPIO controller | Data AXI4 |
| `0xE004_1000` | 4 KiB | UART | APB |

The addresses remain in ARMv7-M Device/peripheral default-map regions, so the
core does not allocate cache lines for peripheral accesses. Existing external
AXI and APB apertures remain available for addresses outside these windows.

## Bus Contracts

The QSPI and GPIO modules expose full AXI4 slave ports with one-bit IDs and one
outstanding transaction. The shared `m3_axi4_register_slave` adapter accepts
aligned, one-beat, 32-bit `INCR` accesses and converts them to a held simple
register request:

```text
reg_req
reg_we
reg_addr[31:0]
reg_wdata[31:0]
reg_wstrb[3:0]
reg_rdata[31:0]
reg_ready
reg_error
```

Illegal burst length, transfer size, burst type, ID, unaligned address, or a
missing `WLAST` returns `SLVERR` without silently changing the access shape.
The adapter supports independent AW and W arrival. Reads complete with one
`R` beat carrying `RLAST`.

The UART is an APB slave. It completes only in the APB ACCESS phase and honors
`PSTRB` on register writes. No peripheral assumes zero-latency bus access.

## Peripheral Requirements

### UART

- Independent 16-entry, 8-bit TX and RX FIFOs.
- Programmable integer baud divider, 8N1 default operation.
- APB data, status, control, and divider registers.
- Overrun reporting and FIFO-count status.
- `uart_txd` serial output; `uart_rxd` serial input synchronized internally.

### QSPI

- Programmable SPI mode 0-3 and integer clock divider.
- Command, address, dummy, and data phases.
- Single-, dual-, and quad-lane command/address/data selection.
- TX preload FIFO and RX result FIFO for indirect QSPI-flash transfers.
- Explicit chip-select and busy/done status.
- Separate output data, output enable, and input lanes so board-level pads can
  be implemented without vendor I/O primitives inside the controller.

### GPIO

- 32 bidirectional pads with direction, output, atomic set, atomic clear, and
  atomic toggle registers.
- Direct readback register and per-byte write-strobe support.
- One-cycle register access after the AXI handshake, suitable for bit-banged
  control and interrupt polling.

## Integration

`cortex_m3_soc` routes only the documented internal address windows to the new
peripherals. Unmapped data AXI traffic continues to the external data AXI4
master pins. Unmapped APB traffic continues to the external APB master pins.
The external instruction AXI path is unchanged.

The peripheral interrupt outputs are exposed at the SoC boundary rather than
hard-wired to fixed NVIC lines. This preserves the existing 16-input `irq`
contract and lets each board integration choose interrupt assignments.

## Verification

Each peripheral has a focused testbench covering reset values, register
read/write behavior, data-path operation, and error or boundary conditions.
The shared AXI register adapter has a protocol test. The SoC integration test
checks internal address decoding and confirms that the existing external AXI
and APB paths still operate.

Acceptance requires:

- `make test` passes.
- `make lint` passes with warning-enabled Icarus elaboration.
- The UART loopback/FIFO test, QSPI single/dual/quad command test, GPIO pad
  test, and SoC routing test all report a clean PASS.

## Delivery Record

Implementation status is updated here as each stream lands:

- [x] shared AXI register adapter and protocol test
- [x] UART RTL, test, and register notes
- [x] QSPI RTL, test, and register notes
- [x] GPIO RTL, test, and register notes
- [x] SoC decode, CPU integration test, and compatibility notes
- [x] full regression and lint
