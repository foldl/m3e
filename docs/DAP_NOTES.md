# SWJ-DP and MEM-AP Notes

## Scope

`rtl/debug/m3_swj_dp.v` and `rtl/debug/m3_mem_ap.v` provide an educational,
synthesizable ADIv5-style Debug Access Port. `cortex_m3_soc` instantiates the
pair and routes the MEM-AP APB master to CoreDebug, DWT/FPB, and SCS:

- a two-wire SWD front end with a bidirectional `SWDIO` pin;
- a four-wire JTAG front end with a 16-state TAP;
- DP bank-zero accesses to `DPIDR`, `ABORT`, `CTRL/STAT`, `SELECT`, and
  `RDBUFF`;
- one word-only MEM-AP containing `CSW`, `TAR`, and `DRW`; and
- one 32-bit APB master with wait-state support, `PSLVERR`, sticky error
  reporting, and one outstanding AP transaction.

This is not a complete CoreSight component. It does not implement ROM tables,
authentication, trace, multiple APs, AHB-AP attributes, or a production
physical layer. The MEM-AP uses APB rather than the Cortex-M3's AHB-Lite AP.
The integrated SoC routes it to the debug PPB apertures, not to a general
system-memory window.

Source material:

- Cortex-M3 Technical Reference Manual r2p0, Chapter 11 System Debug and
  Chapter 13 Debug Port;
- ARMv7-M Architecture Reference Manual, Chapter C1 ARMv7-M Debug; and
- `docs/M3E-3_PLAN.md`.

## Module Interfaces

### `m3_swj_dp`

```verilog
module m3_swj_dp #(
    parameter [31:0] DPIDR_VALUE  = 32'h2BA0_1477,
    parameter [31:0] IDCODE_VALUE = 32'h4BA0_0477,
    parameter [31:0] AP_IDR_VALUE = 32'h2477_0011
) (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        swclk,
    inout  wire        swdio,

    input  wire        tck,
    input  wire        tms,
    input  wire        tdi,
    output reg         tdo,

    output wire        m_apb_psel,
    output wire        m_apb_penable,
    output wire        m_apb_pwrite,
    output wire [31:0] m_apb_paddr,
    output wire [31:0] m_apb_pwdata,
    output wire [3:0]  m_apb_pstrb,
    input  wire        m_apb_pready,
    input  wire [31:0] m_apb_prdata,
    input  wire        m_apb_pslverr,

    output wire        ap_busy
);
```

`clk` is the system/debug APB clock. `swclk` and `tck` are asynchronous pin
clocks. They are synchronized into the `clk` domain and edge-detected there.
All DP registers and the APB master are in the system-clock domain.

The SWD and JTAG pin groups are separate. This avoids requiring a chip-level
shared-pin mux in simulation, but means the module does not itself perform the
standard two-wire/four-wire physical pin-sharing switch sequence. Only one
transport should be active at a time. If both are active, SWD owns the MEM-AP
request path.

### `m3_mem_ap`

```verilog
module m3_mem_ap #(
    parameter [31:0] AP_IDR_VALUE = 32'h2477_0011
) (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        access_req,
    input  wire        access_write,
    input  wire [1:0]  access_addr,
    input  wire [31:0] access_wdata,
    output reg  [31:0] access_rdata,
    output reg         access_response_valid,
    output reg         access_error,
    output reg  [1:0]  access_response_addr,
    input  wire        access_response_ack,
    output reg         access_fault_pulse,
    output wire        access_busy,
    output reg  [31:0] csw_q,
    output reg  [31:0] tar_q,
    output wire [31:0] ap_idr,

    output reg         m_apb_psel,
    output reg         m_apb_penable,
    output reg         m_apb_pwrite,
    output reg  [31:0] m_apb_paddr,
    output reg  [31:0] m_apb_pwdata,
    output reg  [3:0]  m_apb_pstrb,
    input  wire        m_apb_pready,
    input  wire [31:0] m_apb_prdata,
    input  wire        m_apb_pslverr
);
```

`access_addr` is `A[3:2]`: `0` is CSW, `1` is TAR, and `3` is DRW. Writes are
posted. `access_fault_pulse` reports a write-side APB error. Read responses
remain valid until acknowledged by `access_response_ack`.

## Stable Identification Values

| Value | Default |
|---|---|
| `DPIDR` | `0x2BA01477` |
| JTAG `IDCODE` | `0x4BA00477` |
| Educational MEM-AP `IDR` | `0x24770011` |

The values are parameters and are stable across reset. They are educational
identification constants, not a claim to reproduce a specific ARM product's
full identification or behavior.

## SWD Subset

### Framing

- Line reset is detected after 50 consecutive high `SWDIO` samples while the
  target is not driving.
- The request is eight bits, LSB first:

```text
bit 0  Start = 1
bit 1  APnDP
bit 2  RnW
bit 3  A[2]
bit 4  A[3]
bit 5  Parity over APnDP, RnW, A[2], A[3]
bit 6  Stop = 0
bit 7  Park = 1
```

- The target drives `ACK[2:0]` as `001` OK, `010` WAIT, or `100` FAULT.
- A successful read returns 32 data bits LSB first followed by even parity.
- A successful write receives 32 data bits LSB first followed by even parity.
- Invalid request framing or parity returns FAULT.
- Target-directed ACK and read-data bits change on detected SWCLK falling
  edges. Host request and write-data bits are sampled on detected rising edges.

The host model in `sim/debug/m3_swd_host_model.vh` uses a low idle level between
transactions and sends the standard high start bit after that setup.

### DP address map

| `APnDP` | `A[3:2]` | Read | Write |
|---|---|---|---|
| 0 | 0 | `DPIDR` | `ABORT` |
| 0 | 1 | `CTRL/STAT` | `CTRL/STAT` |
| 0 | 2 | `SELECT` | `SELECT` |
| 0 | 3 | `RDBUFF` | FAULT |
| 1 | 0 | AP CSW | AP CSW |
| 1 | 1 | AP TAR | AP TAR |
| 1 | 3 | AP DRW | AP DRW |

Only DP bank zero is implemented. `SELECT.APSEL` must be zero and
`SELECT.APBANKSEL` must be zero for an AP access. Other AP selections return
FAULT and set `STICKYERR`.

### DP status

`CTRL/STAT` implements:

| Bit | Field |
|---|---|
| 31 | `CSYSPWRUPACK` |
| 30 | `CSYSPWRUPREQ` |
| 29 | `CDBGPWRUPACK` |
| 28 | `CDBGPWRUPREQ` |
| 7 | `STICKYERR` |
| 6 | `WDATAERR` |
| 5 | `STICKYORUN` |

Power-up request bits complete immediately by setting their corresponding ACK
bits. Writing `0x50000000` therefore reads back with the upper nibble `F`.

`ABORT` uses these bits:

| Bit | Effect in this subset |
|---|---|
| 0 | `DAPABORT`: clear status errors |
| 1 | `STKCMPCLR`: clear transaction-complete state |
| 2 | `STKERRCLR`: clear `STICKYERR` |
| 3 | `WDERRCLR`: clear `WDATAERR` |
| 4 | `ORUNERRCLR`: clear `STICKYORUN` |

There is no HABORT sideband or bus-matrix reset in this educational APB
implementation.

## MEM-AP and APB Behavior

The MEM-AP is word-only:

- CSW reset value is `0x00000002`;
- `SIZE` is forced to `010` (32 bits);
- `AddrInc[1:0]` is writable and increments TAR by four on a successful
  transfer, wrapping within the current 4KB page;
- CSW read data includes live `TRANSINPROG` at bit 7;
- TAR is the full 32-bit APB address; and
- DRW issues a 32-bit APB read or write with all four write strobes asserted.

APB SETUP and ACCESS are generated explicitly. `PREADY` may remain low for any
number of system-clock cycles. A successful APB read creates a held AP
response. `PSLVERR` on a read creates a held FAULT response; on a write it
creates `access_fault_pulse`. Both fault cases make the DP set `STICKYERR`.

Only one APB transaction is outstanding. While it is active:

- SWD AP requests return WAIT;
- an SWD AP read starts the APB transaction and returns WAIT, then the same
  read is retried after completion and returns OK or FAULT with data;
- JTAG AP reads issue a request scan and capture the response on a later scan;
  the response scan does not issue another AP transaction; and
- JTAG AP writes attempted while busy set `STICKYORUN`.

AP writes are posted after a successful SWD ACK. Their eventual `PSLVERR` is
observable by reading DP `CTRL/STAT.STICKYERR`.

The last successful MEM-AP read is also stored in DP `RDBUFF`.

## JTAG Subset

The TAP implements the complete 16-state IEEE 1149.1 transition graph and
supports:

| IR value | Instruction | DR width |
|---|---|---|
| `0x1` | IDCODE | 32 |
| `0xA` | DPACC | 35 |
| `0xB` | APACC | 35 |
| `0xF` | BYPASS | 1 |

Test-Logic-Reset loads `IDCODE`. The 35-bit DPACC/APACC word is:

```text
[31:0]  data
[32]    RnW: 0 = write, 1 = read
[34:33] A[3:2]
```

TDO changes on detected TCK falling edges; TMS and TDI are sampled on detected
TCK rising edges. A DP read request is issued in one scan, and the returned
data is captured by a following DPACC scan. APACC reads follow the same rule
after the APB response is available.

## SoC Integration

The `m_apb_*` ports are a complete APB master. `cortex_m3_soc`:

1. Instantiates `m3_swj_dp` with physical `swclk/swdio` and
   `tck/tms/tdi/tdo` pins.
2. Connects the DAP APB master and legacy `dbg_*` input to one arbitrated
   debug APB router.
3. Gives the DAP ownership while its `PSEL` is active; the legacy path receives
   no completion during that interval.
4. Routes `0xE000EDF0-0xE000EDFF` to `m3_debug_unit`, where
   `0x0F0`-`0x0FC` select `DHCSR/DCRSR/DCRDR/DEMCR`.
5. Routes DWT (`0xE0001000-0xE0001FFF`), FPB
   (`0xE0002000-0xE0002FFF`), and the remaining SCS/MPU window
   (`0xE000E000-0xE000EFFF`, excluding CoreDebug) to the core `debug_ppb_*`
   port.
6. Returns `PSLVERR` for other debug addresses and exposes `dap_ap_busy` at the
   SoC boundary.

The integrated result is intentionally narrower than a full system DAP: it
does not provide a general external system-memory AP. An integrated test
bit-bangs SWD to halt/resume the SoC core through `DHCSR`, access FPB registers,
and read SCS CPUID.

The shared debug router returns `PSLVERR` for an unmapped address so the DAP
records a fault instead of hanging. The legacy direct debug APB input remains
available as a separate simulation/integration path. Both sources are
multiplexed before CoreDebug, system-debug, and SCS, so they cannot issue
simultaneous requests to those target blocks.

For board use, `swdio` needs the appropriate bidirectional pad or external
tri-state buffer and a pull-up. The synchronized pin clocks require each SWCLK
or TCK half-period to contain enough system-clock edges for reliable capture.
The directed simulation uses a 100 MHz system clock and much slower debug
clocks. No timing constraints or vendor I/O primitives are included.

## Verification

`sim/debug/tb_m3_swj_dp.v` bit-bangs both pin interfaces. It checks:

- SWD line reset, request/ACK framing, request parity rejection, read parity,
  `DPIDR`, power control, `SELECT`, and `RDBUFF`;
- AP TAR and DRW writes and reads through the actual APB pins;
- APB wait states and one-outstanding-transaction WAIT behavior;
- APB read FAULT and write `PSLVERR`;
- `STICKYERR` set and `ABORT.STKERRCLR` clear;
- JTAG reset/IDCODE, IR scanning, DPACC, APACC, BYPASS transitions, and AP
  TAR/DRW access.

`sim/tb_m3_soc.v` additionally verifies the integrated route: SWD CoreDebug
halt/resume, FPB register access, SCS CPUID access, legacy direct debug APB,
and compact trace output.

Direct verification:

```bash
iverilog -g2005 -Wall -I rtl -I sim/debug \
    -s tb_m3_swj_dp -o /tmp/tb_m3_swj_dp.vvp \
    sim/debug/tb_m3_swj_dp.v sim/debug/m3_dap_apb_memory.v \
    rtl/debug/m3_swj_dp.v rtl/debug/m3_mem_ap.v
vvp /tmp/tb_m3_swj_dp.vvp
```

Expected final line: `PASS: m3_swj_dp`.

## Deliberate Limits

- No four-wire/two-wire physical pin sharing switch sequence, nTRST, SWO, or
  target authentication.
- No AP ROM table, component discovery, multiple APs, AP bank other than zero,
  DP bank other than zero, or AP `IDR` access through `SELECT.APBANKSEL=F`.
- No byte or halfword AP transfers, packed transfers, or 8-bit/16-bit APB
  strobes.
- No multi-master AP arbitration or transaction queues.
- No DAPABORT sideband to cancel an already-active APB transfer.
- No trace, ETM, ITM, TPIU, or commercial CoreSight protocol completeness.
