# AXI4-Lite and APB Bridges

## AXI4-Lite

`rtl/bus/m3_axi4lite_master.v` provides one outstanding AXI4-Lite transaction.
The CPU side uses:

```text
cpu_req, cpu_addr, cpu_we, cpu_wdata, cpu_wstrb
cpu_rdata, cpu_ready, cpu_error
```

Writes independently handshake AW and W, hold attributes stable until their
respective READY signals, and complete on B. Reads complete on R. Non-OKAY
BRESP/RRESP responses become `cpu_error`. Completion is a one-cycle pulse with
exactly one signal asserted: OKAY sets `cpu_ready=1, cpu_error=0`; non-OKAY
sets `cpu_ready=0, cpu_error=1`.

## APB

`rtl/bus/m3_apb_bridge.v` drives APB SETUP and ACCESS phases from the same CPU
request protocol. It holds address, write data, and strobes stable until
PREADY. A successful transfer sets `cpu_ready=1, cpu_error=0`; an asserted
PSLVERR at completion sets `cpu_ready=0, cpu_error=1`.

The SoC routes data addresses `0xE0040000-0xE00FFFFF` through this external
APB master. Internal SCS/MPU addresses in `0xE000E000-0xE000EFFF` remain local
to the core.

## SoC Integration

- I-cache miss traffic connects to one AXI4-Lite master.
- D-cache/non-cacheable RAM traffic connects to a second AXI4-Lite master.
- External peripheral accesses in the `0xE0040000-0xE00FFFFF` aperture connect
  to the APB bridge.
- CoreDebug is a separate APB slave on `dbg_*`, so debugger traffic cannot
  conflict with the CPU peripheral master.

AXI bursts, multiple outstanding IDs, write interleaving, and APB protection
attributes are intentionally outside M3E-2.

