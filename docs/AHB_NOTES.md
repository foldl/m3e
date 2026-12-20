# Tang-20K AHB-Lite Fabric

## Selected profile

The Tang-20K and Zynq-7020 tops instantiate `cortex_m3_soc_ahb`. That facade
selects `USE_AHB=1` inside the optional dual-profile `cortex_m3_soc` and exposes
no AXI ports. The generic `cortex_m3_soc`, its AXI profile, and the AXI RTL/tests
remain available as an optional integration.

In the AHB profile the instruction and data cache-line burst interfaces feed two
independent AHB-Lite masters. The same physical 32 KiB RAM provides independent
instruction and data AHB slave ports.

The Tang profile retains APB only for:

- the internal UART at `0xE0041000-0xE0041FFF`;
- the external non-cacheable peripheral fallback.

QSPI at `0x40000000-0x40000FFF` and GPIO at `0x40001000-0x40001FFF` are
internal AHB slaves. Cacheless CPU loads and stores are routed directly to the
data AHB master.

The QSPI controller also provides conventional 4-wire SPI when
`CONTROL.SPI_4WIRE=1`: IO0 is MOSI and IO1 is MISO. On Tang this maps to
T6/T7/P8/R8 for MOSI/SCLK/CS_n/MISO, while IO2 and IO3 remain available for
quad transfers. Physical SWD is enabled on SWCLK=T9 and SWDIO=P9.

## Bus subset

The implementation uses 32-bit AHB-Lite transfers:

| Signal | Supported values |
|---|---|
| `HADDR` | Word-aligned burst base address |
| `HTRANS` | `IDLE`, `NONSEQ`, `SEQ` |
| `HBURST` | `INCR` (`3'b001`) |
| `HSIZE` | Byte, halfword, or word |
| `HWRITE` | Read or write |
| `HPROT` | Instruction `4'b0010`, data `4'b0011` |
| `HWDATA` | 32-bit write data |
| `HSTRB` | AMBA 5 AHB write-byte strobes |
| `HREADY` | Variable-latency response extension |
| `HRESP` | One-bit classic AHB-Lite `OKAY`/`ERROR` |
| `HRDATA` | 32-bit read data |

The masters support one held CPU-side command at a time and one to four
32-bit beats. An address phase is followed by its data phase; the next address
phase starts only after the current data phase completes. This intentionally
trades pipelining for a small, readable control path.

The AHB RAM returns one wait state while its synchronous block-RAM read
completes. The register slaves accept aligned, word-sized register accesses and
use `HSTRB` to preserve byte-write behavior.

## Modules

| Module | Purpose |
|---|---|
| `rtl/bus/m3_ahb_lite_burst_master.v` | Cache held-burst to AHB-Lite master |
| `rtl/bus/m3_ahb_lite_register_slave.v` | AHB-Lite to peripheral register contract |
| `rtl/memory/m3_ahb_lite_dual_port_ram.v` | Independent instruction/data AHB RAM |
| `rtl/memory/m3_ahb_ram_storage_portable.v` | Simulation storage backend |
| `synth/tang-20k/src/m3_ahb_ram_storage_gowin.v` | Gowin BSRAM backend |

`m3_qspi` and `m3_gpio` each expose both the AHB-Lite register interface and
the legacy AXI interface. Tang instantiates them with `USE_AHB=1`; the AXI path
is compiled out in that configuration.

## Verification

- `sim/bus/tb_m3_ahb_lite_bus.v` checks multi-beat writes and reads, `HSTRB`
  byte masking, sequential addresses, ready handling, and error responses.
- `sim/peripherals/tb_m3_ahb_peripherals.v` checks QSPI register and serial
  launch behavior plus GPIO direction, output, and input paths through AHB.
- `sim/tb_tang_m3_soc_thumb2_uart.v` boots the firmware through the Tang AHB
  instruction and data fabric and validates the complete Hello World UART
  stream.

The Gowin 1.9.12.04 Tang flow completes synthesis, placement, routing, and
bitstream generation for the AHB/SPI/SWD profile. The 27 MHz board oscillator
is divided by two to a 13.5 MHz SoC clock. The placed result uses 14,021 LUTs,
979 ALUs, 4,477 registers, and 16 BSRAM blocks. It has zero setup/hold timing
violations at 13.5 MHz and 6.829 ns worst setup margin.
