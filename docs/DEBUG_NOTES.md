# Debug Subsystem Notes

## Scope

The M3E-3 core and SoC debug integration provides:

- CoreDebug halt, resume, single-step, and architectural register transfer;
- four DWT comparators for instruction-PC and data-address matches, including
  masked ranges, read/write watchpoints, sticky match status, a cycle counter,
  and PC sampling;
- four FPB version-2 comparators with halfword-granular breakpoints and
  word-granular Code-to-SRAM remapping;
- a compact trace queue for instruction retirement, exception entry/exit,
  watchpoints, FPB events, and DWT events;
- `DEMCR.TRCENA`, `MON_EN`, and vector-catch controls exported by the debug
  unit;
- HardFault and MemManage vector catch, plus reset-catch matching in the core;
  and
- physical SWD/JTAG SWJ-DP and MEM-AP access to the integrated CoreDebug,
  DWT/FPB, and SCS debug PPB windows.

This remains an educational debug subsystem. DebugMonitor exception delivery,
commercial ETM/ITM/TPIU protocol encoding, and the full architectural debug
event/counter set are not implemented.

Source files:

- `rtl/cortex_m3_core.v`
- `rtl/core/m3_fetch_unit.v`
- `rtl/debug/m3_debug_unit.v`
- `rtl/debug/m3_system_debug.v`
- `rtl/debug/m3_dwt.v`
- `rtl/debug/m3_fpb.v`
- `rtl/debug/m3_trace_unit.v`
- `rtl/debug/m3_swj_dp.v`
- `rtl/debug/m3_mem_ap.v`
- `sim/debug/tb_m3_core_debug.v`
- `sim/debug/tb_root_debug.v`
- `sim/debug/tb_m3_swj_dp.v`
- `sim/tb_m3_soc.v`

## CoreDebug APB Register Map

`m3_debug_unit` is an APB slave. Address comparisons use `PADDR[11:0]`,
allowing the legacy debug port or the DAP MEM-AP to place CoreDebug at its
architectural base and access these offsets:

| Offset | Register | Behavior |
|---|---|---|
| `0xDF0` | DHCSR | Key-protected `C_DEBUGEN`, `C_HALT`, `C_STEP`, and status |
| `0xDF4` | DCRSR | Core-register transfer selector; write-only |
| `0xDF8` | DCRDR | Core-register data temporary |
| `0xDFC` | DEMCR | Trace, monitor, and vector-catch control subset |

DHCSR writes require `DBGKEY = 0xA05F`. Access to DCRSR while the core is
running does not start a transfer and returns an APB error.

Controls exported by the debug unit:

| Signal | Source | Use |
|---|---|---|
| `debug_enable` | `DHCSR.C_DEBUGEN` | Enables debug-event halting |
| `trace_enable` | `DEMCR.TRCENA` | Enables compact trace packets |
| `monitor_enable` | `DEMCR.MON_EN` | Exposed; Monitor exception delivery is not implemented |
| `monitor_pending/step/request` | `DEMCR[19:17]` | Exposed monitor controls |
| `vector_catch[10:0]` | `DEMCR[10:4,0]` | HardFault, MemManage, and reset catch |

DEMCR readback masks reserved bits and retains `TRCENA`, `MON_*`, `VC_*`, and
`VC_CORERESET`.

## SoC Debug Connectivity

`cortex_m3_soc` connects the debug-unit control outputs to the core and the
core debug-event output back to the debug unit:

- `debug_enable` gates event-driven halt;
- `trace_enable` gates compact trace;
- `vector_catch` feeds the core's DEMCR vector-catch comparators; and
- FPB, DWT, and vector-catch events enter `m3_debug_unit`.

The SoC has two debug APB sources feeding one shared router:

- `dbg_*`, the legacy direct APB slave used by existing tests and alternate
  integrations; and
- the `m3_swj_dp` MEM-AP APB master driven by physical SWD or JTAG scans.

While the DAP is selecting the debug register block, it owns the APB path.
The legacy `dbg_*` slave does not complete until the DAP request deasserts.
The router sends CoreDebug addresses (`0xE000EDF0-0xE000EDFF`) to
`m3_debug_unit`; DWT (`0xE0001000-0xE0001FFF`), FPB
(`0xE0002000-0xE0002FFF`), and the remaining SCS/MPU window
(`0xE000E000-0xE000EFFF`, excluding CoreDebug) go through the core
`debug_ppb_*` port. Unmapped addresses return `PSLVERR`.

## CPU PPB Debug Window

The core handles these Private Peripheral Bus accesses internally:

| Address range | Owner |
|---|---|
| `0xE0001000-0xE0001FFF` | DWT |
| `0xE0002000-0xE0002FFF` | FPB |
| `0xE000E000-0xE000EFFF` | SCS/MPU |

These accesses do not appear on the external data port. DWT/FPB traffic uses
the same strobes and held-request timing as the internal SCS path.

The physical DAP reaches the CoreDebug subset, the DWT/FPB system-debug
window, SCS/MPU, RAM, and internal AHB peripherals. Its APB-to-AHB-Lite bridge
arbitrates against the CPU data master. `sim/tb_m3_soc.v` verifies SWD CoreDebug
halt/resume, FPB register access, and SCS CPUID access; the DAP unit benches
also cover the AHB bridge and AP discovery registers.

## FPB Fetch Integration

The FPB sees the original architectural fetch address. Its outputs are applied
as follows:

- MPU instruction checks use the original fetch address.
- Breakpoint matching uses the original fetch address and is latched with the
  fetched instruction until it reaches the execute boundary.
- A remap comparator changes only the external instruction address supplied to
  caches and memory. The fetch unit retains the original PC, so PC-relative
  operands and redirect calculations continue to use the architectural
  address.
- A matched breakpoint produces a debug event and prevents the matched
  instruction from executing; halt occurs only when `C_DEBUGEN` is set.

Breakpoints are halfword-granular. Remap is word-granular through
`FP_REMAP[28:5]`. FPB control writes require the FP_CTRL key bit.

## DWT Integration

`m3_dwt` receives registered core events:

- instruction retirement and the retired PC for instruction monitors;
- a one-cycle data-access event after a scalar, multiple, or dual memory
  transaction completes; and
- address, write direction, size, and data for data monitors.

The registered data-event path avoids a combinational loop between a
watchpoint halt request and the access condition that generated it.
Comparator `FUNCTION.MATCHED` remains sticky and clears on a FUNCTION read.

Read, write, and read/write watchpoints assert `watchpoint_request`. The core
converts that request into `debug_event_valid`; `m3_debug_unit` turns it into a
halt request only while `DHCSR.C_DEBUGEN` is set. With debug disabled, DWT
instrumentation remains passive.

The implemented counter subset is the cycle counter plus PC sample. Other
architectural counters and profiling extensions remain absent.

## Compact Trace

`DEMCR.TRCENA` enables a four-entry trace queue at the core and SoC boundary:

| `trace_kind` | Event |
|---|---|
| `1` | Instruction retire |
| `2` | Exception entry |
| `3` | Exception exit |
| `4` | Watchpoint |
| `5` | FPB breakpoint |
| `6` | DWT trace event |

The port exposes `trace_valid`, `trace_ready`, kind, PC, address, data, and
exception number. This is an observational interface, not an ETM/ITM/TPIU
wire protocol. Simultaneous sources use a fixed priority and set the trace
unit's overflow flag. `sim/tb_m3_soc.v` checks that the SoC boundary emits
trace packets.

## Vector Catch

- `VC_HARDERR` catches HardFault before exception stacking begins.
- `VC_MMERR` catches MemManage before exception stacking begins.
- `VC_CORERESET` catches the core immediately after reset-vector processing,
  before the first instruction executes.
- A vector-catch event enters halt only when halting debug is enabled.

The core-level reset-catch path is implemented. In the current single-reset
SoC, CoreDebug and the core reset together, so integrated reset catch requires
debug-power-domain controls or another mechanism that retains `C_DEBUGEN` and
`DEMCR.VC_CORERESET` across processor reset.

## Core Halt Rules

- A debug-event halt is accepted at an instruction boundary.
- FPB breakpoints are recognized before the matched instruction executes.
- DWT data watchpoints complete the monitored transaction before halt.
- A halt request arriving during a multi-cycle operation waits for a safe
  instruction boundary.
- Instruction fetch pauses while halted or halt-pending.
- A DCRSR transfer is accepted only while halted.
- Resume clears halt and step state.
- Step releases one instruction and re-enters Debug state after completion.

## Verification

Focused core integration:

```bash
iverilog -g2005 -Wall -I rtl -I sim -s tb_m3_core_debug \
    -o /tmp/tb_m3_core_debug.vvp \
    rtl/*.v rtl/core/*.v rtl/debug/*.v rtl/memory/*.v \
    rtl/subsystem/*.v rtl/bus/*.v rtl/cache/*.v \
    sim/m3_memory_model.v sim/debug/tb_m3_core_debug.v
vvp /tmp/tb_m3_core_debug.vvp
```

The bench covers FPB breakpoint halt, remap execution with original PC/MPU
addresses, DWT read/write watchpoint events and halts, retire/exception/DWT
trace packets, PPB register effects, disabled-debug/trace gating, and
HardFault vector catch.

Direct-core elaboration:

```bash
iverilog -g2005 -Wall -I rtl -s cortex_m3_core -t null \
    rtl/*.v rtl/core/*.v rtl/debug/*.v rtl/memory/*.v \
    rtl/subsystem/*.v rtl/bus/*.v rtl/cache/*.v
```

SoC debug and trace coverage is in `sim/tb_m3_soc.v`. The physical protocol
subset is covered by `sim/debug/tb_m3_swj_dp.v` and documented in
[DAP_NOTES.md](DAP_NOTES.md).

## Current Limits

- DebugMonitor exception delivery and `MON_PEND/MON_STEP/MON_REQ` behavior are
  not implemented; the fields are exposed.
- Integrated reset catch is not retained across the SoC reset.
- DWT counters beyond the cycle counter/PC sample subset are absent or
  storage-only.
- Trace is a compact educational event stream, not ETM/ITM/TPIU.
- DCRSR while running returns `PSLVERR` instead of deferring.
- Register transfer fields follow the educational core's writable state.
- The physical DAP reaches CoreDebug, DWT/FPB, and SCS/MPU, not general
  external system memory.
