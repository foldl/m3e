# M3E-3 Delivery Record: Precise Faults, Burst Caches, and Physical Debug

## Status

M3E-3 is implemented as a synthesizable educational Verilog extension. The
five planned areas have RTL, directed tests, and SoC integration:

1. precise MemManage vector-4 delivery;
2. two-way set-associative instruction and data caches with write-back;
3. full AXI4 INCR bursts for cache fills and dirty writebacks;
4. DWT/FPB/core-trace integration and DEMCR vector catch; and
5. physical SWD/JTAG SWJ-DP plus one MEM-AP.

The implementation remains simulation- and synthesis-oriented. No FPGA device,
vendor primitive, timing constraint, or board-specific pin assignment is added.

## Source Material

- `docs/ARMv7-M Architecture Reference Manual.pdf`
- `docs/Cortex-M3 Technical Reference Manual (r2p0).pdf`

Relevant architecture chapters:

- B1 exceptions and fault behavior;
- B2 memory model, cache maintenance, and MemManage faults;
- B3 SCS, CFSR/MMFSR/MMFAR, SHCSR, and PPB rules;
- C1 CoreDebug, DWT, trace, FPB, and the Debug Access Port; and
- Cortex-M3 TRM chapters 10, 11, 13, 16, and 17.

## Delivered Architecture

### MemManage

- MPU instruction and data violations set `CFSR.IACCVIOL` or
  `DACCVIOL`.
- `SHCSR.MEMFAULTENA` enables vector-4 delivery when the MemManage group
  priority is eligible.
- Data violations capture the rejected access address in `MMFAR` and set
  `MMFSR.MMARVALID`; instruction-only violations clear `MMARVALID`.
- `SHCSR.MEMFAULTPENDED` and `SHCSR.MEMFAULTACT` track pending, entry, and
  return state.
- The stacked return PC is the faulting instruction address. For LDM/STM and
  LDRD/STRD, each beat is MPU-checked and `MMFAR` identifies the rejected beat.
- A disabled or priority-blocked fault escalates to HardFault, sets
  `HFSR.FORCED`, and does not set normal MemManage active state.
- Earlier completed beats of a multi-transfer instruction remain visible;
  the rejected beat and remaining beats are suppressed, and the handler can
  retry the instruction.

### Default memory map

The MPU enforces default-map instruction and cache attributes when the MPU is
disabled or background access is used:

- Code and top-bit `100` are Normal WT cacheable;
- top-bit `001` SRAM and `011` RAM are Normal WB cacheable+bufferable;
- top-bit `010` peripheral/device is non-cacheable and instruction-XN;
- top-bit `101` shared device and top-bit `110`/`111` device/system are
  non-cacheable and instruction-XN; and
- enabled matching regions override those attributes for their ranges.

### Caches

- Both caches are two-way set-associative, 16-set, 16-byte-line caches with
  true LRU and 512 bytes of data storage by default.
- The instruction cache is read-only and publishes a full line only after a
  successful fill.
- The data cache supports WB write-allocate and WT operation.
- A WB write miss selects an invalid way first, then LRU; a dirty victim is
  fully written back before replacement fill.
- A WB write hit dirties the line without immediate bus traffic.
- WT misses bypass allocation and WT hits issue a one-beat write before
  updating the cached bytes.
- Addressed/all clean, invalidate, and clean-invalidate maintenance is
  implemented over held request/response ports.
- Fill, eviction, and maintenance errors preserve recoverable line and dirty
  state rather than publishing partial data.

### Cache coherence

The SoC implements ordered single-core coherence for CPU writes:

1. freeze instruction/data cache request and completion paths;
2. clean the matching WB data line and wait for successful writeback; and
3. invalidate the matching instruction-cache line.

Code-region WT writes complete their bus update before I-cache invalidation.
APB writes are excluded from the sequence. The design does not provide
multi-master snooping or maintenance broadcasts.

### Burst bus contract

The caches and AXI4 master share one held-burst contract:

```text
burst_req
burst_addr
burst_we
burst_len[3:0]          // AXI AxLEN encoding: beats - 1
burst_wdata[127:0]      // up to four 32-bit beats
burst_wstrb[15:0]
burst_rdata[127:0]
burst_ready
burst_error
```

The instruction and data paths each instantiate a full AXI4 INCR master with
one-bit ID ports fixed to zero. The supported subset is one to four 32-bit
beats, `AxSIZE=2`, byte strobes, independent AW/W handshakes, `WLAST`,
`RLAST`, and one outstanding transaction per master. Non-OKAY responses and
protocol violations map to `burst_error`. A read error is retained while the
remaining beats are drained so the next transaction is not misaligned.

There is no support for multiple outstanding transactions, IDs beyond one
bit, write interleaving, or interconnect-level coherence.

### DWT, FPB, and trace

- DWT has four comparators, address masks, PC/data matching, read/write
  watchpoints, sticky match status, a cycle counter, and PC sampling.
- FPB has four version-2 comparators with halfword-granular breakpoints and
  word-granular Code-to-SRAM remapping.
- MPU checks and PC-relative calculations use the original instruction
  address; only the external fetch address is remapped.
- A four-entry compact trace queue emits instruction retire, exception
  entry/exit, watchpoint, FPB, and DWT events.
- `DEMCR.TRCENA` gates trace and `DHCSR.C_DEBUGEN` gates halting from FPB/DWT
  and vector-catch events.
- `VC_HARDERR`, `VC_MMERR`, and `VC_CORERESET` are implemented.

### Physical debug transport

- `m3_swj_dp` exposes physical SWD (`SWCLK/SWDIO`) and JTAG
  (`TCK/TMS/TDI/TDO`) pins.
- The DP implements bank-zero `DPIDR`, `ABORT`, `CTRL/STAT`, `SELECT`, and
  `RDBUFF`, with SWD request/ACK/parity handling and a 16-state JTAG TAP.
- One word-only MEM-AP implements `CSW`, `TAR`, and `DRW` and drives one APB
  master with wait-state, `PSLVERR`, sticky-error, and ABORT-clear behavior.
- The SoC routes DAP APB accesses to CoreDebug, DWT/FPB, and SCS through a
  shared debug router and core `debug_ppb_*` port. The legacy direct debug
  APB port remains as an alternate source.
- The integration bench bit-bangs SWD to halt/resume the SoC core, accesses
  FPB registers and SCS CPUID, and reads the trace boundary.

## Module Boundaries

| Area | Primary modules |
|---|---|
| MemManage | `cortex_m3_core.v`, `m3_scs.v`, `m3_scb.v`, `sim/tb_root_memmanage.v` |
| Associative caches | `rtl/cache/m3_instruction_cache.v`, `rtl/cache/m3_data_cache.v` |
| Burst AXI | `rtl/bus/m3_axi4_burst_master.v`, `sim/m3_axi4_burst_memory_model.v` |
| DWT/FPB/trace | `m3_dwt.v`, `m3_fpb.v`, `m3_trace_unit.v`, `m3_system_debug.v` |
| Physical DAP | `m3_swj_dp.v`, `m3_mem_ap.v`, SWD/JTAG protocol tests |
| SoC integration | `cortex_m3_soc.v`, cached AXI/APB and coherence tests |

## Verification

Commands:

```bash
make test-unit
make test-smoke
make test-regression
make test
make lint
```

The regression connects `tb_root_memmanage`, cache LRU/WB/WT benches,
`tb_m3_axi4_burst_master`, `tb_m3_core_debug`, DWT/FPB/trace leaves,
`tb_m3_swj_dp`, `tb_m3_soc_wb_sram`, `tb_m3_soc_coherence`,
`tb_m3_soc_mpu_fault`, and `tb_m3_soc`. The SoC bench checks cached AXI/APB
operation, legacy debug APB, physical SWD halt/resume through CoreDebug, FPB
register and SCS CPUID access through the core debug PPB, and trace packet
emission.

## Completed Definition of Done

- All five feature areas have synthesizable RTL and directed verification.
- MemManage status, address, priority, escalation, and return state are tested.
- Cache associativity, LRU, dirty writeback, maintenance, WT, and coherence are
  tested.
- AXI burst length, AW/W order, `WLAST`/`RLAST`, wait states, errors, and
  read-error draining are tested.
- DWT/FPB register programming, debug-event behavior, trace, and HardFault
  vector catch are tested.
- Physical SWD and JTAG command sequences are tested through the DAP. SWD
  reaches integrated SoC CoreDebug, FPB, and SCS targets; JTAG reaches
  CoreDebug halt/resume through the same SoC debug router.
- The current regression and warning-enabled lint entry points are documented.

## Remaining Limits

- DebugMonitor exception delivery is not implemented; only monitor controls
  are exposed.
- Commercial ETM/ITM/TPIU and full architectural trace encoders are absent.
- AXI IDs beyond one bit, multiple outstanding transactions, write
  interleaving, and multi-master cache coherence are absent.
- The DAP has DP bank zero and AP bank zero only, word-only `CSW`, no AP ROM
  table, no AP `IDR` bank, no byte/halfword/packed transfers, no HABORT
  sideband, and no physical two-/four-wire pin-sharing sequence.
- Integrated reset catch requires retained CoreDebug control across processor
  reset.
- Derived stacking/unstacking MemManage faults, tail chaining, late arrival,
  and interruptible/continuable LDM/STM remain outside the implemented
  exception subset.
- FPGA synthesis, timing closure, and board-specific debug-pin constraints
  remain outside this stage.

`runtime/` remains intentionally ignored by Git.
