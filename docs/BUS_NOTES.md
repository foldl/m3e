# AXI4 Burst, APB, and SoC Buses

## AXI4 Burst Masters

`rtl/bus/m3_axi4_burst_master.v` converts the cache held-burst interface into
one AXI4 INCR transaction. The SoC instantiates one master for the instruction
cache path and one for the data cache path. Both masters have a one-bit ID and
support the educational subset of one to four 32-bit beats.

The external AXI4 ports expose:

```text
AWID, AWADDR, AWLEN, AWSIZE, AWBURST, AWPROT, AWVALID, AWREADY
WDATA, WSTRB, WLAST, WVALID, WREADY
BID, BRESP, BVALID, BREADY
ARID, ARADDR, ARLEN, ARSIZE, ARBURST, ARPROT, ARVALID, ARREADY
RID, RDATA, RRESP, RLAST, RVALID, RREADY
```

`AxLEN` uses the AXI encoding `beats - 1`. `AxSIZE` is fixed to `3'b010`
(four bytes), `AxBURST` is `INCR`, and all IDs are zero. Start addresses are
word aligned. The standalone master rejects unsupported lengths and unaligned
commands. Directional monitors check every accepted AW/AR transaction for the
four-beat limit and for a final byte that would cross a 4 KiB boundary. The
shared AXI model also rejects boundary or attribute violations.

AW and W handshakes may occur in either order. `WLAST` is asserted on the final
write beat, and a write completes only after B. Reads complete after all R
beats; `RLAST` is required on the final beat. Non-OKAY responses, a wrong ID,
an early or missing pre-final last flag, or an unsupported command produce one
`burst_error` completion. A read error on an intermediate R beat is retained
while the master drains the remaining beats, so a failed burst cannot consume
the first beat of the next transaction. The burst-master test covers a
four-beat write-response error and an error on beat two of a four-beat read.

AXI4-Lite remains available as a standalone bridge in
`rtl/bus/m3_axi4lite_master.v`, but it is no longer instantiated on either SoC
cache path.

## APB Burst Adapter

`rtl/bus/m3_apb_burst_adapter.v` maps the cache held-burst interface to the
existing APB master signals. APB has no burst payload, so only a one-beat
request (`burst_len = 0`) is legal. The adapter uses the low 32 bits of burst
write data and the low four write strobes, returns the APB read word in
`burst_rdata[31:0]`, and zero-extends the unused read payload.

A multi-beat request produces `burst_error` without starting an APB SETUP or
ACCESS phase. A normal APB `PREADY` completes the burst; `PSLVERR` becomes
`burst_error`. The request fields must remain stable until `burst_ready` or
`burst_error`.

## SoC Integration

- Instruction-cache misses connect to the instruction AXI4 burst master.
- Data-cache fills, dirty writebacks, and non-cacheable RAM access connect to
  the data AXI4 burst master.
- Data addresses `0xE0040000-0xE00FFFFF` connect to the APB burst adapter.
- The legacy `dbg_*` port and physical SWJ-DP/MEM-AP share an arbitrated
  debug APB router. Debug traffic reaches CoreDebug, DWT/FPB, and SCS without
  entering the CPU's external peripheral APB path.

The data path selects APB or AXI from the cache's completed burst address, not
from the transient CPU request. This keeps the selected response channel stable
for the complete held-burst command.

The two AXI masters are independent. The educational SoC does not implement
multiple outstanding transactions, write interleaving, exclusive AXI
transactions, or an interconnect-level cache-coherence protocol. Ordering
between the CPU caches is handled at the SoC cache-maintenance boundary
described in [CACHE_NOTES.md](CACHE_NOTES.md).

## Verification

Focused tests are:

- `sim/bus/tb_m3_axi4_burst_master.v`
- `sim/bus/tb_m3_apb_burst_adapter.v`
- `sim/tb_m3_soc.v`
- `sim/tb_m3_soc_coherence.v`
- `sim/tb_m3_soc_mpu_fault.v`
- `sim/tb_m3_soc_wb_sram.v`

The SoC tests use `sim/m3_axi_shared_memory_model.v`, a two-port full-AXI4
shared byte memory. It checks burst attributes and 4 KiB boundaries, supports
AW/W arrival in either order, and can inject a read error on an individual R
beat or a whole-transaction write error.
