# AXI4 INCR-Burst Infrastructure

## Scope

`rtl/bus/m3_axi4_burst_master.v` converts the M3E-3 educational CPU-side burst
contract into one AXI4 INCR transaction. It has one outstanding transaction,
uses fixed AXI ID zero, emits 32-bit beats (`AxSIZE=2`), and drives `WLAST` on
the final write beat. A read completes only after the master has consumed the
requested beats and observed `RLAST` on the final beat.

The CPU-side command reaches the master through:

```text
burst_req
burst_addr[31:0]
burst_we
burst_len[3:0]        // AXI AxLEN encoding: beats - 1
burst_wdata[127:0]
burst_wstrb[15:0]
burst_rdata[127:0]
burst_ready
burst_error
```

`burst_req` and all command fields are held until exactly one of
`burst_ready` or `burst_error` pulses for one clock. The requester then drops
`burst_req`. The master does not accept another command until it observes that
deassertion, so a held request cannot create a duplicate transaction.

The packed CPU data transport represents one to four 32-bit beats. Therefore
the accepted subset is `burst_len=0..3`, and `burst_addr[1:0]` must be zero.
AXI `AxLEN` is the supplied value. An unsupported length or unaligned address
produces a one-cycle `burst_error` without creating any AXI traffic.

For both payloads, beat zero occupies the least-significant 32 bits. A
four-beat write therefore maps:

```text
AWADDR                  = burst_addr
beat 0 WDATA/WSTRB      = burst_wdata[31:0]   / burst_wstrb[3:0]
beat 1 WDATA/WSTRB      = burst_wdata[63:32]  / burst_wstrb[7:4]
beat 2 WDATA/WSTRB      = burst_wdata[95:64]  / burst_wstrb[11:8]
beat 3 WDATA/WSTRB      = burst_wdata[127:96] / burst_wstrb[15:12]
```

A read returns beat zero in `burst_rdata[31:0]`; unused upper words are zero.

## Master Interface

The RTL module is:

```text
m3_axi4_burst_master (
    input  wire         clk,
    input  wire         reset_n,

    input  wire         burst_req,
    input  wire [31:0]  burst_addr,
    input  wire         burst_we,
    input  wire [3:0]   burst_len,
    input  wire [127:0] burst_wdata,
    input  wire [15:0]  burst_wstrb,
    output reg  [127:0] burst_rdata,
    output reg          burst_ready,
    output reg          burst_error,

    output wire [0:0]   m_axi_awid,
    output wire [31:0]  m_axi_awaddr,
    output wire [3:0]   m_axi_awlen,
    output wire [2:0]   m_axi_awsize,
    output wire [1:0]   m_axi_awburst,
    output wire [2:0]   m_axi_awprot,
    output wire         m_axi_awvalid,
    input  wire         m_axi_awready,
    output wire [31:0]  m_axi_wdata,
    output wire [3:0]   m_axi_wstrb,
    output wire         m_axi_wlast,
    output wire         m_axi_wvalid,
    input  wire         m_axi_wready,
    input  wire [0:0]   m_axi_bid,
    input  wire [1:0]   m_axi_bresp,
    input  wire         m_axi_bvalid,
    output wire         m_axi_bready,

    output wire [0:0]   m_axi_arid,
    output wire [31:0]  m_axi_araddr,
    output wire [3:0]   m_axi_arlen,
    output wire [2:0]   m_axi_arsize,
    output wire [1:0]   m_axi_arburst,
    output wire [2:0]   m_axi_arprot,
    output wire         m_axi_arvalid,
    input  wire         m_axi_arready,
    input  wire [0:0]   m_axi_rid,
    input  wire [31:0]  m_axi_rdata,
    input  wire [1:0]   m_axi_rresp,
    input  wire         m_axi_rlast,
    input  wire         m_axi_rvalid,
    output wire         m_axi_rready
)
```

AW and W are offered independently and remain valid until their own ready
signals complete. A write completes only on the B response. `BREADY` remains
asserted while the write transaction is active. A read completes only on the
final requested R beat. `RREADY` remains asserted while the read transaction
is active.

For a successful transaction, `burst_ready=1` and `burst_error=0`. A non-OKAY
B/R response, a response ID other than zero, an early or missing final
`RLAST`, or an unsupported CPU-side command sets `burst_error=1` and
`burst_ready=0`. A read error is sticky: remaining requested beats are still
drained through nominal `RLAST` so the master and slave return to idle with no
stranded response. Read data is retained on this educational interface even
when `burst_error` is asserted.

## Memory Model

`sim/m3_axi4_burst_memory_model.v` is a directed-test AXI4 slave. Its only
parameter is `MEM_BYTES`, which defaults to 65536 and must be a power of two.
It is a simulation model, not a synthesizable memory.

Test-control inputs, held stable for an active transaction:

```text
cfg_aw_wait_cycles[7:0]
cfg_w_wait_cycles[7:0]
cfg_b_wait_cycles[7:0]
cfg_ar_wait_cycles[7:0]
cfg_r_wait_cycles[7:0]
cfg_write_error
cfg_read_error
cfg_read_error_beat[3:0]
```

The remaining ports are the standard AXI4 signals `s_aw*`, `s_w*`, `s_b*`,
`s_ar*`, `s_r*`. The model implements INCR addressing and little-endian byte
strobes for each W beat. It commits each write once, only after AW and the
entire W burst are present. `cfg_write_error` returns SLVERR and suppresses the
memory update, allowing a test to prove that the failed write had no side
effect. `cfg_read_error` returns SLVERR on `cfg_read_error_beat`; later beats
continue normally through final RLAST.

## Directed Coverage

`sim/bus/tb_m3_axi4_burst_master.v` checks:

- one-beat and four-beat writes and reads;
- AWADDR/ARADDR, AxLEN, AxSIZE, AxBURST, and fixed ID zero;
- WLAST only on the final write beat and RLAST only on the final read beat;
- W completing before AW and AW completing before W;
- independent AW, W, B, AR, and R wait states;
- stable AW/W/AR/R payloads while stalled and a stable latched CPU command;
- little-endian byte strobes and exact packed read data;
- OKAY completion, injected B error, and an injected mid-burst R error;
- read draining and recovery after an error;
- no repeated transaction while `burst_req` remains asserted; and
- unsupported CPU-side length failing without AXI traffic.

## Regression Wiring

`make lint` automatically collects `rtl/bus/m3_axi4_burst_master.v`.
`scripts/run_unit_tests.sh` and `scripts/run_regression.sh` already select
`tb_m3_axi4_burst_master`:

```bash
run_test tb_m3_axi4_burst_master \
    sim/bus/tb_m3_axi4_burst_master.v \
    sim/m3_axi4_burst_memory_model.v \
    rtl/bus/m3_axi4_burst_master.v
```

The equivalent direct check is:

```bash
iverilog -g2005 -Wall -I rtl -s tb_m3_axi4_burst_master \
    -o /tmp/tb_m3_axi4_burst_master.vvp \
    sim/bus/tb_m3_axi4_burst_master.v \
    sim/m3_axi4_burst_memory_model.v \
    rtl/bus/m3_axi4_burst_master.v
vvp /tmp/tb_m3_axi4_burst_master.vvp
```

`cortex_m3_soc` attaches one master to each cache burst port, keeps the AXI ID
width at one bit, and avoids issuing another command until the current
`burst_ready`/`burst_error` pulse has been observed and `burst_req` is low.
