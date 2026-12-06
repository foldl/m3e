# M3E-2 Plan: Cache, MPU, Debug, AXI/APB

> Historical record. This page describes the M3E-2 baseline. Items that were
> deferred here and delivered by M3E-3 are marked below; use
> [M3E-3_PLAN.md](M3E-3_PLAN.md) and [COMPATIBILITY.md](COMPATIBILITY.md) for
> the current implementation boundary.

## Objective

The implemented M3E-2 extension adds four subsystems to the integrated M3E-1
core while preserving its educational Verilog style and existing regression:

1. instruction and data caches with explicit cacheability controls;
2. a PMSAv7-compatible MPU with eight protection regions;
3. halting debug with CoreDebug register access; and
4. AXI4-Lite memory interfaces plus an APB peripheral/debug bridge.

The implementation remains simulation- and synthesis-oriented, but no FPGA
device, vendor primitive, or board timing constraint is selected in this phase.

## Implementation Status

- Phase 1 is implemented for the listed cache, MPU, debug-unit, AXI4-Lite, and
  APB modules, with directed unit tests.
- Phase 2 is implemented for MPU pre-transaction checks, CFSR/HFSR HardFault
  escalation, and halt/step/register-transfer debug hooks. Full MemManage
  exception delivery was deferred in M3E-2 and is delivered in M3E-3.
- Phase 3 is implemented in `cortex_m3_soc`: caches, attributes, dual AXI4-Lite
  masters, external APB routing, CoreDebug APB, and data-write instruction-line
  invalidation.
- Phase 4 has `make test` and `make lint` entry points, cached AXI/APB,
  coherence, debug, and MPU integration programs, and this documentation
  refresh.

The current regression includes shared-memory cache coherence, instruction-side
MPU faults, and SoC MPU rejection with no AXI/APB transaction. `make test` is
the authoritative full-suite command.

## Historical Architecture Decisions

- The existing `cortex_m3_core` ready/error ports remain the CPU-side contract.
- Caches are transparent optional layers between the core and AXI4-Lite masters.
- Both caches are direct-mapped and use four-word (16-byte) lines.
- The instruction cache is read-only.
- The data cache is write-through. It does not allocate on writes.
- Cache allocation is allowed only when the MPU/default map marks an access
  Normal, Cacheable.
- A successful data write invalidates the corresponding instruction-cache line
  in the SoC wrapper so single-core self-modifying code remains coherent.
- The MPU implements eight unified PMSAv7 regions. Higher region numbers have
  priority. Alias registers at `0xE000EDA4`-`0xE000EDB8` are supported.
- Execute Never and access permissions are checked before a request reaches a
  cache or bus.
- MPU violations are reported to the core fault path. The M3E-2 baseline set
  the CFSR instruction/data violation bit and HFSR `FORCED`, then entered
  HardFault. M3E-3 adds precise vector-4 MemManage delivery and escalation.
- Debug is halting debug, not full ETM/ITM/DWT trace. It provides CoreDebug
  control, halt/resume/step, and core-register access.
- The SoC exposes separate instruction and data AXI4-Lite masters, matching the
  core's Harvard front end, plus an APB master for slow peripherals.
- Internal SCS and MPU registers remain local to the core; external APB addresses
  are routed through the APB bridge.

## Module Contracts

### Cache modules

`m3_instruction_cache` and `m3_data_cache` use a request/completion handshake on
both sides:

```text
cpu_req / cpu_ready / cpu_error
mem_req / mem_ready / mem_error
```

Request attributes remain stable while a transaction is outstanding. Cache
enable, cacheable-region inputs, and invalidate controls are explicit.

### MPU

`m3_mpu` exposes:

- a register-side interface for the five MPU register groups and alias writes;
- instruction and data permission checks;
- execute-never checks;
- cacheable/bufferable/shareable attributes; and
- enabled/background-region state.

### Debug

`m3_debug_unit` is an APB slave implementing:

- `DHCSR` at offset `0x0F0`;
- `DCRSR` at offset `0x0F4`;
- `DCRDR` at offset `0x0F8`; and
- `DEMCR` at offset `0x0FC`.

It emits halt, resume, step, and register-transfer commands to the core. Core
register transfers include R0-R12, SP, LR, PC, xPSR, MSP, and PSP.

### Bus modules

- `m3_axi4lite_master` adapts one core-side request into AXI4-Lite AW/W/B or
  AR/R transactions.
- `m3_apb_bridge` adapts the same core-side protocol into APB SETUP/ACCESS
  transfers and reports `PREADY`/`PSLVERR`.
- `cortex_m3_soc` composes the core, MPU, caches, AXI masters, APB bridge, and
  debug APB port.

## Delivery Phases

### Phase 1: Standalone subsystem RTL and tests

Status: implemented for the currently documented subset.

- implement cache modules;
- implement PMSAv7 MPU;
- implement debug unit and CoreDebug registers;
- implement AXI4-Lite and APB adapters.

Acceptance:

- every module compiles under Icarus Verilog with `-Wall`;
- directed tests cover hit/miss/bypass/invalidate, MPU permissions/XN/priority,
  debug key/register access, and AXI/APB wait/error behavior;
- no module assumes zero-latency memory.

### Phase 2: Core fault and debug hooks

Status: the M3E-2 subset implemented MPU HardFault escalation and halting
debug; M3E-3 subsequently delivered MemManage vector 4.

- add MPU request checks to instruction and data paths;
- add MemManage fault status/selection and HardFault escalation;
- add halted, step, and debug register-transfer control to the core;
- preserve existing instruction semantics while halted.

Acceptance:

- scalar and first-beat violations block the target request; later
  multiple/dual-transfer violations block that beat and all remaining beats;
  earlier completed beats may remain visible in the current subset;
- halt stops architectural retirement;
- step retires one instruction;
- debugger reads/writes produce the same architectural state as execution.

### Phase 3: SoC integration

Status: implemented with single-outstanding AXI4-Lite masters and the documented
external APB aperture.

- connect caches and MPU attributes;
- route instruction/data accesses to AXI4-Lite;
- route external APB/PPB accesses through the APB bridge;
- connect the debug APB port.

Acceptance:

- cached program execution and uncached device accesses work in one simulation;
- data writes invalidate matching instruction lines;
- AXI and APB wait states do not duplicate side effects;
- faulting accesses do not create AXI or APB transactions.

### Phase 4: Regression and documentation

Status: implemented for the commands and tests described in `docs/TESTING.md`,
including the additional instruction-side MPU and SoC MPU-fault benches.

- extend `make test` and `make lint`;
- add integrated cached/AXI/APB/debug/MPU programs;
- update architecture, compatibility, and usage documentation.

Acceptance:

- all M3E-1 tests still pass;
- all M3E-2 directed and integrated tests pass;
- no unresolved warning-enabled elaboration diagnostics;
- remaining limitations are explicit.

## M3E-2 Deferred Items and Current Status

| M3E-2 deferred item | M3E-3 status |
|---|---|
| Associative caches and write-back dirty-line eviction | Delivered: two-way LRU, WB-WA/WT, dirty burst eviction |
| MemManage vector 4 and fault-address/status precision | Delivered for MPU faults, including MMFAR and escalation |
| DWT, FPB, watchpoints, and trace output | Delivered as the documented educational subset |
| AXI bursts | Delivered as one- to four-beat AXI4 INCR traffic |
| Full DebugMonitor exception semantics | Still not implemented |
| More than one AXI ID/outstanding transaction and write interleaving | Still not implemented |
| Multi-master cache-maintenance broadcast | Still not implemented |
| Speculative cache fills and branch prediction | Still not implemented |
| AHB-Lite compatibility shims, FPGA timing, and board integration | Still outside this stage |

