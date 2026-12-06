# M3E-4 Integration Notes

## Integration Levels

`cortex_m3_core` is the reusable processor with its original ready/error
instruction and data ports, internal SCS/PPB, MPU/default-map checking,
MemManage selection, DWT/FPB, compact trace, and debug hooks.

`cortex_m3_soc` is the current M3E-4 integration. It adds:

- two-way instruction and data caches with maintenance ports;
- independent instruction/data full AXI4 INCR masters with one-bit IDs;
- an external APB burst adapter;
- an internal APB UART at `0xE0041000-0xE0041FFF`;
- internal QSPI and GPIO slaves on the data AXI path;
- CoreDebug plus a shared legacy/physical-debug APB router;
- physical SWD/JTAG SWJ-DP and one word-only MEM-AP; and
- the compact trace stream at the SoC boundary.

The core still treats memory as variable latency. Requests hold address, write
data, and strobes stable until completion. The SoC preserves that contract
while translating cache traffic into AXI4 bursts or one-beat APB accesses.

## Execution and Boot

The core is an instruction-boundary engine with logical Fetch,
Decode/Register Read, and Execute stages. Scalar instructions retire in one
execution cycle. Memory, divide, long multiply, and multiple/dual transfers use
explicit completion states while the front end holds the current instruction.

After reset:

1. Read vector-table word `0x00000000` into SP_main.
2. Read vector-table word `0x00000004`.
3. Drop bit zero, enter at the resulting Thumb address, and set EPSR.T from
   the vector's bit zero.

Caches are disabled at reset. Software enables them with `CCR.IC` (bit 17) and
`CCR.DC` (bit 16). MPU/default-map attributes still control cacheability when
the caches are enabled.

## SoC Address Routing

The core handles internal PPB accesses without an external data transaction:

- `0xE000E000-0xE000EFFF`: SCS and MPU;
- `0xE0001000-0xE0001FFF`: DWT; and
- `0xE0002000-0xE0002FFF`: FPB.

External data accesses are routed as follows:

| Address range | Destination |
|---|---|
| `0x40000000-0x40000FFF` | Internal QSPI controller |
| `0x40001000-0x40001FFF` | Internal GPIO controller |
| `0xE0041000-0xE0041FFF` | Internal APB UART |
| Other `0xE0040000-0xE00FFFFF` addresses | External APB burst adapter/master |
| Other data addresses | Data cache, then data AXI4 burst master |
| Instruction addresses | Instruction cache, then instruction AXI4 burst master |
| `0xE000EDF0-0xE000EDFF` | CoreDebug register subset via the shared debug APB router |
| `0xE0001000-0xE0002FFF` | Core DWT/FPB system-debug PPB via `debug_ppb_*` |
| Other `0xE000E000-0xE000EFFF` | Core SCS/MPU PPB via `debug_ppb_*` |

The debug destinations are available to both the legacy `dbg_*` input and
the physical SWD/JTAG MEM-AP. The DAP has priority while its `PSEL` is active.
Legacy 12-bit-style addresses are normalized to `0xE000E...`, allowing a
transport to use offsets such as `0xDF0` for CoreDebug. Unmapped debug
addresses return `PSLVERR`.

## AXI4 Burst Contract

The cache-side contract is:

```text
burst_req
burst_addr[31:0]
burst_we
burst_len[3:0]          // AXI AxLEN encoding: beats - 1
burst_wdata[127:0]
burst_wstrb[15:0]
burst_rdata[127:0]
burst_ready
burst_error
```

A command and all attributes remain stable until exactly one of
`burst_ready` or `burst_error`. Beat zero occupies the least-significant 32
bits. Cache fills and dirty writebacks use four beats; bypass and APB traffic
use one beat.

Each SoC master exposes full AXI4 AW/W/B and AR/R channels with one-bit IDs.
The masters support AXI INCR bursts of one to four 32-bit beats, fixed ID
zero and `AxSIZE=2`, independent AW/W handshakes, `WLAST`, `RLAST`, and
non-OKAY/RID/BID error mapping. Intermediate read errors are retained while
remaining beats are drained.

There is one outstanding transaction per master and no write interleaving or
multi-ID operation. The AXI4-Lite bridge remains available as a standalone
module but is not on either SoC cache path.

## Caches, Policies, and Coherence

Both caches have 16 sets, two ways, 16-byte lines, true LRU replacement, and
512 bytes of data storage by default. Instruction-cache misses fill complete
cacheable lines and publish only after a successful burst.

The data cache supports:

- WB write-allocate when the selected access is cacheable and bufferable;
- WT behavior when an access is cacheable but not bufferable; and
- full bypass for non-cacheable and APB/device accesses.

A WB write hit dirties the line without an immediate bus transaction. A WB
miss selects the invalid way first, then LRU. A dirty victim is written back as
a complete four-beat burst before the replacement fill. WT write hits issue a
one-beat bus write and update cached bytes only after success.

The cache maintenance port supports addressed/all clean, invalidate, and
clean-invalidate. Clean preserves valid lines. Invalidate discards without
writeback. Clean-invalidate commits dirty data before invalidating. Bus errors
leave dirty victims valid and dirty and do not publish partial fills.

Each successful CPU data write outside the APB aperture starts the SoC
coherence sequence:

1. freeze CPU-side cache requests and completions;
2. clean the matching WB data line and wait for successful writeback; and
3. invalidate the corresponding instruction-cache line.

If the data clean fails, the dirty line remains valid and the I-cache line is
not invalidated. Code-region WT writes finish their bus write before I-cache
invalidation. APB writes do not start this sequence.

There is no external multi-master coherence protocol, snoop path, or
cache-maintenance broadcast.

## Default Memory Attributes

The MPU reports default-map attributes even when `MPU_CTRL.ENABLE` is zero.
The default map is:

| Address top bits | Region | Cacheability | Instruction |
|---|---|---|---|
| `000` | Code | Normal WT | Executable |
| `001` | SRAM | Normal WB, bufferable | Executable |
| `010` | Peripheral | Device, non-cacheable | XN |
| `011` | RAM | Normal WB, bufferable | Executable |
| `100` | RAM | Normal WT | Executable |
| `101` | Shared Device | Device/shareable, non-cacheable | XN |
| `110`, `111` | Device/System | Non-cacheable | XN |

An enabled matching region overrides the default attributes for its range.
With the MPU disabled, data permission is unrestricted, but instruction XN
from the default map is still enforced. `PRIVDEFENA` similarly preserves the
default XN/cache attributes for privileged background accesses.

## MPU and Fault Behavior

The MPU checks instruction fetch and each scalar, multiple-transfer, and
dual-transfer data beat before it reaches the caches or external buses. The
address and read/write direction are selected for the actual pending beat, so
LDM/STM and both LDRD/STRD halves are checked independently. It supports eight
regions, overlap priority, subregions, AP permissions, XN, `PRIVDEFENA`,
`HFNMIENA`, and RBAR/RASR aliases for regions 0-2. `FAULTMASK` is not treated
as the `HFNMIENA` high-priority-handler condition.

Condition-failed load/store instructions are not sent to the MPU or bus.
Unprivileged stores to the internal PPB/SCS write path are blocked and routed
to HardFault, preventing MPU, NVIC, and SCB modification.

An MPU violation suppresses the rejected transaction. Instruction and data
violations set CFSR `IACCVIOL`/`DACCVIOL`. Data faults set `MMFAR` and
`MMARVALID`; instruction-only faults clear `MMARVALID`. When
`SHCSR.MEMFAULTENA` is set and priority allows, delivery enters vector 4 and
updates `SHCSR.MEMFAULTPENDED`/`MEMFAULTACT`. A disabled or priority-blocked
fault sets `HFSR.FORCED` and enters HardFault.

`tb_root_memmanage` verifies enabled vector-4 data delivery, instruction-side
status, disabled escalation, BASEPRI masking, higher-priority MemManage
delivery, and a later-beat multi-transfer fault with exact `MMFAR` and
instruction-level return PC. For later-beat faults, earlier completed beats
remain visible and the handler restarts the incomplete instruction.

## Debug and Trace

`m3_debug_unit` implements halt/resume/step control and CoreDebug register
access. `DHCSR` writes require key `0xA05F`; register transfers through
`DCRSR`/`DCRDR` are accepted only while halted. A halt during a multi-cycle
operation remains pending until the core reaches an instruction boundary.

Supported register selectors include R0-R12, current SP, LR, PC, xPSR, MSP,
PSP, and packed CONTROL/FAULTMASK/BASEPRI/PRIMASK.

The SoC connects the debug-unit controls to the core:

- `C_DEBUGEN` enables debug-event halting;
- `DEMCR.TRCENA` enables compact trace;
- `DEMCR` vector-catch controls drive HardFault, MemManage, and reset-catch
  matching; and
- core FPB/DWT/vector-catch events return to the debug unit.

FPB and DWT register windows remain CPU PPB accesses when software accesses
them. The physical DAP now routes APB MEM-AP transactions to CoreDebug,
the core DWT/FPB window, and SCS through the core `debug_ppb_*` port. It does
not expose a general system-memory AP.

DebugMonitor exception delivery remains absent. Integrated reset catch also
needs retained `C_DEBUGEN`/`DEMCR.VC_CORERESET` across processor reset; the
SoC resets CoreDebug and the core together.

## Physical SWD/JTAG

`m3_swj_dp` provides a synchronous SWD front end, a 16-state JTAG TAP, DP bank
zero, and one word-only MEM-AP. Supported DP registers are `DPIDR`, `ABORT`,
`CTRL/STAT`, `SELECT`, and `RDBUFF`; supported AP registers are `CSW`, `TAR`,
and `DRW`. A successful AP access is converted to APB and routed to CoreDebug,
DWT/FPB, or SCS according to the target address.

The DAP uses separate SWD and JTAG pin groups; it does not implement the
physical two-/four-wire pin-sharing switch sequence. Only DP bank zero and AP
bank zero are available. CSW forces 32-bit size, supports address
increment/wrap within the current 4 KB page, and does not provide byte,
halfword, packed, or non-zero AP-bank transfers. Errors set `STICKYERR` and are
clearable through `ABORT`.

SWD and JTAG protocol benches cover line/JTAG reset, framing and parity,
DPIDR/CTRL/SELECT/RDBUFF, AP TAR/DRW, APB wait states, read/write faults,
sticky-error clearing, and DPACC/APACC/BYPASS scans. The SoC bench additionally
verifies SWD CoreDebug halt/resume, FPB register access, and SCS CPUID access
through the core debug-PPB route. These are simulation tests, not an external
commercial-probe test.

## Verification

`make test` runs unit, smoke, and regression groups. The regression includes
the M3E-1/M3E-2 programs and M3E-3 cache, burst-AXI, FPB/DWT/trace,
SWJ-DP/MEM-AP, MemManage, write-back SRAM, cache coherence, cached AXI/APB,
and MPU-fault integration benches. `make lint` elaborates the core and SoC
explicitly. See [TESTING.md](TESTING.md) for commands and coverage details.

`runtime/` remains intentionally ignored by Git and is not an integration
dependency.
