# SWJ-DP and MEM-AP Notes

## Scope

`rtl/debug/m3_swj_dp.v`, `rtl/debug/m3_mem_ap.v`, and
`rtl/debug/m3_debug_rom.v` provide a synthesizable ADIv5 Debug Access Port for
the M3E SoC. `cortex_m3_soc` routes the MEM-AP to CoreDebug, DWT/FPB, SCS, and
the system AHB-Lite fabric:

- a two-wire SWD front end with a bidirectional `SWDIO` pin;
- a four-wire JTAG front end with a 16-state TAP;
- DP bank-zero accesses to `DPIDR`, `ABORT`, `CTRL/STAT`, `SELECT`, and
  `RDBUFF`;
- one word-only MEM-AP containing `CSW`, `TAR`, `DRW`, and read-only `IDR`; and
- one 32-bit APB master with wait-state support, `PSLVERR`, sticky error
  reporting, and one outstanding AP transaction;
- AP `BASE` and `CFG` registers and banked data registers `BD0`-`BD3`;
- the ARMv7-M CoreSight component ID / ROM-table window; and
- an APB-to-AHB-Lite bridge with CPU/debug arbitration for system memory and
  peripheral access.

The ROM table follows ARMv7-M Table C1-3 in ARM DDI 0403E.d, page C1-686:
SCS, DWT, and FPB are present; ITM, TPIU, and ETM are encoded as not present.
The DAP remains a single-core debug implementation and does not provide
authentication, SWO, ETM/ITM trace, multiple APs, or a production physical
layer.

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
  target is not driving. More than 50 clocks are allowed; the sample counter
  saturates, and remaining reset-high clocks are ignored until the first low
  delimiter.
- The standard CMSIS-DAP JTAG-to-SWD sequence (`0xE79E`, LSB first) is
  recognized and ignored until the next line reset. This sequence follows the
  reset-high run directly and does not require an artificial low delimiter.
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

- `RnW` is the raw wire bit: 1 for target-to-host read data and 0 for
  host-to-target write data. Request parity is calculated over raw `RnW`, not
  over a decoded `write` flag.
- The target drives `ACK[2:0]` as `001` OK, `010` WAIT, or `100` FAULT.
- A successful read returns 32 data bits LSB first followed by even parity.
- A successful write receives 32 data bits LSB first followed by even parity.
- CMSIS-DAP uses one turnaround clock after a write ACK before driving WDATA,
  then sends the next request without an extra idle cycle. The RTL has a
  dedicated write-turnaround state and commits the write on the parity-bit
  edge so back-to-back DP/AP operations remain aligned.
- After a write parity bit, J-Link can start the next request on the very next
  rising edge without a trailing low delimiter. Completing a write therefore
  re-arms start detection immediately; this does not change the required low
  delimiter after a line reset.
- After target-driven ACK/read data, the first high clock is the turnaround.
  If J-Link follows it with a high start bit rather than low idle, the parser
  ignores exactly that one turnaround clock and accepts the next high as a
  request start. CMSIS-DAP's low-turnaround/low-idle timing remains valid.
- A malformed request frame or a request with invalid parity receives no ACK.
  The parser discards the frame, remains in the idle state, and resynchronizes
  on the next low-to-high request start. This also prevents J-Link startup
  diagnostic pulses from being misinterpreted as transfers.
- Target-directed ACK and read-data bits change on detected SWCLK falling
  edges. Host request and write-data bits are sampled on detected rising edges.
- Receive processing is delayed by five system clocks after the detected
  SWCLK rise, and SWDIO is sampled after that delay. This tolerates J-Link
  data transitions that occur very close to SWCLK while retaining CMSIS-DAP
  compatibility. Target-driven ACK and read-data transitions remain tied to
  the detected falling edge.
- The optional `m3e_top.DAP_UART_MONITOR` parameter replaces the application
  UART with a 115200-baud `A5 state phase-history 5A` diagnostic stream. Its
  history byte records line reset and every SWD phase reached since reset. Keep
  the parameter at its default `0` for normal firmware operation.
- AP reads are posted. After the initial WAIT retry, a completed result remains
  posted until the next AP read. Each subsequent AP read returns that result and
  posts the following transfer; a final `RDBUFF` read drains and returns the
  last transfer. This matches the block-read sequence emitted by CMSIS-DAP,
  where only the first AP read carries `data == NULL` and the two-word ROM
  fetch consists of two AP reads followed by `RDBUFF`. Clearing the completed
  result on every AP read duplicated every other word and caused the ROM CIDR
  read to fail (`0x0BB0B000`).
- AP writes discard any completed but unread posted result before accepting the
  write, so hosts that switch operations without an explicit `RDBUFF` drain do
  not deadlock behind a stale read response.
- Unsupported APSEL reads clear the posted result to zero so AP discovery
  terminates at AP1.
- The default MEM-AP `CSW` has `MasterType=1`, `DEVICEEN=1`, word size, and
  address increment. `DEVICEEN` is required by pyOCD before it will perform
  CoreSight discovery.

The host model in `sim/debug/m3_swd_host_model.vh` follows each reset-high run
with the low delimiter required by SWD before a request. A JTAG-to-SWD
`0xE79E` sequence can itself begin on that first low bit.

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

Only DP bank zero and AP zero are implemented. `SELECT.APSEL` must be zero.
`SELECT.APBANKSEL=0xF` with `A[3:2]=3` returns the MEM-AP `IDR`; normal
`CSW/TAR/DRW` accesses use `APBANKSEL=0`. Other AP selections return FAULT and
set `STICKYERR`.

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

The Tang-20K profile enables the physical transport and exposes SWD only:
`SWCLK=T9` and `SWDIO=P9`, both with internal pull-ups. JTAG inputs are tied
off in that board top. The DAP remains limited to CoreDebug, DWT/FPB, and the
SCS/MPU debug PPB windows; it does not provide code-load access to system RAM.

Tang bank 3 has a 3.3 V `VCCO3` rail according to the board schematic. The SWD
pins are therefore constrained as `LVCMOS33`, and a normal 3.3 V-referenced
CMSIS-DAP probe can be connected directly. The earlier `LVCMOS18` constraint
did not match the physical bank supply and could make probe sampling unreliable.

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

`sim/debug/tb_m3_swd_sync.v` additionally stresses SWD synchronization:

- CMSIS-DAP startup, idle-high operation, and the `0xE79E` JTAG-to-SWD
  sequence;
- the captured J-Link startup of line resets, switch-sequence scan, short
  SWDIO pulse train, long low idle, and the following normal request;
- J-Link write chains without trailing idle: `ABORT`, `CTRL/STAT` power-up,
  `CTRL/STAT` readback, AP select, and AP IDR read;
- J-Link read-to-write transition with one pull-up turnaround high and no
  intervening low delimiter;
- 50/200-cycle line resets, 0-31 idle-high clocks, mixed idle/noise, and
  aborted-request recovery;
- repeated DPIDR and AP IDR reads;
- synchronous reset during serial traffic and recovery after a parity-invalid
  packet, with and without an intervening line reset.
- immediate next-request issue after a write parity bit, matching the
  Debugprobe PIO transfer sequence.

`sim/debug/tb_m3_swd_request.v` uses hard-coded, independently calculated
raw request bytes for DPIDR read, CTRL/STAT read/write, SELECT write, and AP
DRW read/write. This catches the case where the parser and a helper host model
share the same incorrect `RnW` or parity convention.

The SWD benches can be compiled with `-DSWD_HARDWARE_TIMING` to model the
Tang-20K's 13.5 MHz system clock and 100 kHz SWCLK.

`sim/debug/tb_m3_debug_rom.v` checks the ARMv7-M ROM entries, CoreSight
component classes, SCS/DWT/FPB IDs, MEMTYPE, and read-only behavior.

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

## Tang-20K Hardware Bring-up

The Tang-20K LVCMOS33 build has been programmed and exercised with both the
Raspberry Pi Debugprobe and a
J-Link probe. Captured SWD traffic confirms:

- DPIDR `0x2BA01477`, CTRL/STAT power-up reads, SELECT writes/readback, and
  AP0 IDR `0x24770011` on the wire;
- one-cycle ACK turnaround plus the Debugprobe write-data turnaround; and
- AP IDR data and parity are correct at the SWDIO pin.

Hardware discovery now passes with the J-Link:

- AP0 is the only AHB-AP; AP1 terminates the AP map.
- `BASE = 0xE00FF003`, `CFG = 0x00000000`, and the ROM table exposes SCS,
  DWT, and FPB.
- pyOCD 0.36 identifies Cortex-M3 r0p1, halts and resumes it, reads CPUID
  `0x410FC231`, and reads RAM at `0x20000000`.

The generic pyOCD `cortex_m` target scans until it has seen three invalid APs,
so it probes AP1-AP3 and logs `Error probing AP#...: Memory transfer fault`
for each before stopping. Those APs are deliberately unimplemented and return
FAULT; the messages do not indicate a failed AP0 access. Project tools register
`m3e_cortex_m` with `dp.valid_aps = (0,)` before discovery so only the real
AHB-AP is probed.

After the posted-read pipeline fix, the repaired Raspberry Pi Debugprobe
(CMSIS-DAP v2) also passes full discovery at 100 kHz:
DPIDR `0x2BA01477`, AP0 IDR `0x24770011`, ROM table `0xE00FF000`, SCS, DWT,
FPB, Cortex-M3 r0p1, halt/resume, CPUID `0x410FC231`, and RAM reads.
The same image also discovers, halts, and resumes the core at 500 kHz. A 1 MHz
request returns no ACK because the 13.5 MHz SWCLK synchronizer plus delayed
receive pipeline does not have enough samples per half-cycle. Use 100-500 kHz
for this build.

Both software reset forms now restart a DAP-loaded RAM image:

- `AIRCR.SYSRESETREQ` (bit 2) resets processor execution plus SCB/NVIC state.
- `AIRCR.VECTRESET` (bit 0) resets processor execution while preserving debug
  and SCS state.

The reset pulses are self-clearing. Processor execution re-enters the normal
`BOOT_SP`/`BOOT_PC` sequence from the current `VTOR`, reloading MSP from offset
0 and PC from offset 4. Both reset forms also clear the instruction cache,
optional data cache, and W25Q64 XIP line cache without clearing RAM; a
DAP-replaced boot RAM image therefore executes its new instructions starting
at the reset vector. On hardware, both pyOCD `reset halt` and
`reset halt sw_core` stopped at PC `0x00000080` with MSP `0x20008000`, then
successfully ran the RAM-loaded test program. A relocated vector table at
`0x20001000` was also verified: `VECTRESET` preserved `VTOR=0x20001000`, while
`SYSRESETREQ` cleared `VTOR` and restarted from address zero.

The focused low-level checks are in `tools/jlink_coresight_probe.py` and
`tools/jlink_ap_idr_once.py`.

## Deliberate Limits

- No four-wire/two-wire physical pin sharing switch sequence, nTRST, SWO, or
  target authentication. The SWD parser does recognize the JTAG-to-SWD
  `0xE79E` wake sequence.
- No multiple APs, AP banks other than zero/one/IDR, or DP banks other than
  zero.
- No byte or halfword AP transfers, packed transfers, or 8-bit/16-bit APB
  strobes.
- No transaction queues or HABORT sideband. The debug AHB master arbitrates
  against the CPU data master at the SoC fabric.
- No DAPABORT sideband to cancel an already-active APB transfer.
- No trace, ETM, ITM, TPIU, or commercial CoreSight protocol completeness.
