# M3E-4 Architecture

## Scope

M3E-4 extends the readable M3E-3 core with three integrated peripherals: an
APB FIFO UART, an AXI QSPI controller, and an AXI 32-pad GPIO controller.
M3E-3 added precise MemManage delivery,
associative write-back/write-through caches, full AXI4 INCR cache traffic,
core-level DWT/FPB/trace integration, DEMCR vector catch, and a physical
SWD/JTAG Debug Access Port. The core retains its request/completion memory
contract so it remains usable without the SoC and stays easier to study than
the commercial r2p0 pipeline.

There are two integration levels:

- `rtl/cortex_m3_core.v` contains the processor, internal SCS/PPB, MPU
  checking, exception logic, DWT/FPB/trace, and debug hooks.
- `rtl/cortex_m3_soc.v` instantiates the core with associative caches, two
  AXI4 INCR masters, external AXI/APB fallback ports, internal UART/QSPI/GPIO
  peripherals, CoreDebug plus a legacy debug APB slave, and the physical
  SWJ-DP/MEM-AP.
- `rtl/cortex_m3_soc_ahb.v` is the AHB-only facade used by the Tang-20K and
  Zynq-7020 board integrations. It exposes AHB-Lite instead of AXI ports while
  reusing the common SoC implementation.

Exact cycle timing, branch prediction, commercial ETM/ITM/TPIU packet
encoding, floating point, and the full ARMv7-M debug architecture are not
targets.

## Cortex-M3 Core Interface

The core preserves the held-request instruction and data ports:

```verilog
module cortex_m3_core (
    input  wire        clk,
    input  wire        reset_n,

    output wire        instr_req,
    output wire [31:0] instr_addr,
    input  wire [31:0] instr_rdata,
    input  wire        instr_ready,
    input  wire        instr_error,

    output wire        data_req,
    output wire        data_we,
    output wire [31:0] data_addr,
    output wire [31:0] data_wdata,
    output wire [3:0]  data_wstrb,
    input  wire [31:0] data_rdata,
    input  wire        data_ready,
    input  wire        data_error,

    input  wire [15:0] irq,
    input  wire        event_in,

    input  wire        debug_halt_request,
    input  wire        debug_resume_request,
    input  wire        debug_step_request,
    input  wire        debug_reg_access_valid,
    input  wire        debug_reg_access_write,
    input  wire [6:0]  debug_reg_selector,
    input  wire [31:0] debug_reg_write_data,
    input  wire        debug_enable,
    input  wire        debug_trace_enable,
    input  wire [10:0] debug_vector_catch,

    input  wire        debug_ppb_psel,
    input  wire        debug_ppb_penable,
    input  wire        debug_ppb_pwrite,
    input  wire [31:0] debug_ppb_paddr,
    input  wire [31:0] debug_ppb_pwdata,
    input  wire [3:0]  debug_ppb_pstrb,
    output wire        debug_ppb_pready,
    output wire [31:0] debug_ppb_prdata,
    output wire        debug_ppb_pslverr,

    output wire        sleep,
    output wire        lockup,
    output wire        fault,
    output wire        core_halted,
    output wire        core_retired,
    output wire        core_reg_ready,
    output wire [31:0] core_reg_read_data,

    output wire        debug_event_valid,
    output wire [2:0]  debug_event_kind,
    output wire [31:0] debug_event_pc,
    output wire [31:0] debug_event_address,
    output wire [31:0] debug_event_data,
    output wire        trace_valid,
    input  wire        trace_ready,
    output wire [2:0]  trace_kind,
    output wire [31:0] trace_pc,
    output wire [31:0] trace_address,
    output wire [31:0] trace_data,
    output wire [8:0]  trace_exception,

    output wire        instr_cacheable,
    output wire        data_cacheable,
    output wire        data_bufferable,
    output wire        data_shareable,
    output wire        icache_enable,
    output wire        dcache_enable
);
```

The instruction and data ports use a held-request handshake:

- A requester asserts `*_req` and holds address/write attributes stable until
  the matching `*_ready` or `*_error`.
- Data is sampled only with `*_ready`.
- Addresses are aligned 32-bit word addresses; byte/halfword accesses use
  `data_wstrb` on stores and extract the selected bytes on loads.
- PPB accesses in `0xE000E000-0xE000EFFF` (SCS/MPU),
  `0xE0001000-0xE0001FFF` (DWT), and `0xE0002000-0xE0002FFF` (FPB) are handled
  internally and do not appear on the external data port.

`debug_enable`, `debug_trace_enable`, and `debug_vector_catch` come from
CoreDebug/DEMCR. `debug_event_*` reports FPB, DWT, vector-catch, or reset-catch
events to `m3_debug_unit`. The trace port carries compact retirement,
exception, watchpoint, FPB, and DWT packets and is backpressured by
`trace_ready`.

`debug_ppb_*` is the external debugger port for the core-owned DWT/FPB and
SCS/MPU PPB windows. It uses the same APB setup/access timing as the SoC debug
register route and waits if the CPU is completing a conflicting scalar PPB
access.

`instr_cacheable`, `data_cacheable`, `data_bufferable`, and `data_shareable`
come from the MPU/default-map attribute checker. `icache_enable` and
`dcache_enable` are `CCR.IC` and `CCR.DC`; both enables are zero at reset.

## Default Memory Map

The MPU applies the ARMv7-M default map before considering programmed regions.
Thus cache and instruction-access attributes remain defined while the MPU is
disabled or background execution is used.

| Address top bits | Example region | Default attributes | Instruction |
|---|---|---|---|
| `000` | Code, `0x00000000-0x1FFFFFFF` | Normal WT cacheable | Executable |
| `001` | SRAM, `0x20000000-0x3FFFFFFF` | Normal WB cacheable+bufferable | Executable |
| `010` | Peripheral | Device, non-cacheable | XN |
| `011` | External RAM, `0x60000000-0x7FFFFFFF` | Normal WB cacheable+bufferable | Executable |
| `100` | RAM, `0x80000000-0x9FFFFFFF` | Normal WT cacheable | Executable |
| `101` | Shared Device | Device/shareable, non-cacheable | XN |
| `110`, `111` | Device/System | Non-cacheable | XN |

An enabled matching MPU region replaces the default attributes for that
address. When the MPU is disabled, data permission is unrestricted but
instruction XN from the default map is still enforced.

## SoC Interface

`cortex_m3_soc` exposes:

| Interface | Signals | Behavior |
|---|---|---|
| Clock/reset | `clk`, `reset_n` | Single synchronous domain, active-low reset |
| Interrupt/event | `irq[15:0]`, `event_in` | External IRQ inputs and event wake hook |
| Instruction AXI4 master | `m_axi_i_*` | Read-only full AXI4 INCR master for I-cache line fills and bypasses |
| Data AXI4 master | `m_axi_d_*` | Read/write full AXI4 INCR master for D-cache fills, dirty writebacks, WT writes, and bypasses |
| External APB master | `m_apb_*` | One-beat APB access at the peripheral aperture, with `PREADY`/`PSLVERR` |
| UART | `uart_txd`, `uart_rxd`, `uart_irq` | Internal APB UART with 16-byte TX/RX FIFOs and 8N1 serial framing |
| QSPI | `qspi_sclk`, `qspi_cs_n`, `qspi_io_out/oe/in`, `qspi_irq` | Internal data-AXI QSPI controller with single/dual/quad lanes |
| GPIO | `gpio_pad[31:0]`, `gpio_irq` | Internal data-AXI 32-pad bidirectional GPIO |
| Legacy debug APB input | `dbg_*` | Alternate debug-router source for CoreDebug, DWT/FPB, and SCS/MPU |
| Physical debug pins | `swclk`, `swdio`, `tck`, `tms`, `tdi`, `tdo`, `dap_ap_busy` | SWD/JTAG SWJ-DP and MEM-AP APB master signals |
| Compact trace | `trace_*` | Retire, exception, watchpoint, FPB, and DWT events |
| Status | `sleep`, `lockup`, `fault`, `core_halted` | Core execution/status visibility |
| Memory attributes | `instr_cacheable`, `data_cacheable`, `data_bufferable`, `data_shareable` | MPU/default-map attributes for integration and test visibility |

Each AXI4 master has one 1-bit ID input/output and one outstanding command.
`AxSIZE` is fixed to four bytes, `AxBURST` is `INCR`, `AxLEN` encodes one to
four beats, and IDs are fixed to zero. A write completes on B; a read consumes
all requested R beats and requires `RLAST` on the final beat.

The AXI port table describes the optional dual-profile `cortex_m3_soc`
integration. Board designs use `cortex_m3_soc_ahb`, which exposes independent
instruction and data AHB-Lite masters and no AXI signals.

Internal peripheral windows are:

| Address range | Destination |
|---|---|
| `0x40000000-0x40000FFF` | QSPI controller on the data AXI bus |
| `0x40001000-0x40001FFF` | GPIO controller on the data AXI bus |
| `0xE0041000-0xE0041FFF` | UART on the APB peripheral bus |

Other addresses in the external APB aperture
`0xE0040000-0xE00FFFFF` continue to the external APB master. Internal SCS/MPU
registers remain at `0xE000E000-0xE000EFFF`; DWT and FPB are internal at
`0xE0001000-0xE0002FFF`.

## Pipeline and Completion Model

The architectural pipeline has three logical stages:

1. **Fetch**: request and buffer instruction halfwords, join Thumb-2 halves,
   and redirect after control transfers or exceptions.
2. **Decode**: decode instructions, select operands, expand immediates, and
   evaluate conditions/IT state.
3. **Execute**: compute results, form addresses, access memory, write back, and
   update architectural state.

Variable-latency memory, divide, long multiply, and multiple/dual transfers
use explicit completion states while the front end holds the current
instruction. Exceptions and debug halts are recognized at instruction
boundaries. Halt requests wait for an active multi-cycle operation to reach a
safe completion point.

## Architectural State

- `r0_q` through `r12_q`: general-purpose registers.
- `sp_main_q` and `sp_process_q`: banked stack pointers.
- `lr_q` and `pc_q`: link register and architectural PC.
- `xpsr_q`: APSR and IPSR state; EPSR IT/Thumb state is maintained explicitly.
- `control_q`: Thread privilege and stack selection.
- `primask_q`, `faultmask_q`, `basepri_q`: exception masks.
- Exclusive monitor state for LDREX/STREX.
- Debug halt/step state and CoreDebug register access state.

Reset loads SP from vector word 0 and PC from vector word 1, setting Thumb
state from the vector's bit zero.

## Caches

`m3_instruction_cache` and `m3_data_cache` are two-way set-associative caches
with 16 sets, 16-byte lines, true per-set LRU, and 512 bytes of data storage per
cache by default. A cacheable instruction miss fills a complete line and
publishes it only on a successful burst. A third conflicting tag replaces the
LRU way.

The data cache supports both write policies selected by the SoC:

- WB write-allocate: write hits update cached bytes and set dirty; read/write
  misses select the invalid way first, then LRU, write back a dirty victim,
  fill, and merge a write into the new line.
- WT: write hits issue a one-beat bus write and update the cached bytes only
  after success; write misses bypass without allocating.

Clean, invalidate, and clean-invalidate operate on an addressed line or every
line. Clean writes back dirty data but keeps lines valid. Invalidate discards
without writeback. Clean-invalidate writes back dirty lines and invalidates
only after a successful writeback. Failed fills, evictions, and maintenance
writebacks leave prior line state and dirty data recoverable.

## Coherence and Maintenance

The SoC provides ordered single-core self-modifying-code coherence. A
successful CPU data write outside the APB aperture freezes CPU-side cache
request/completion paths, cleans the matching dirty data line when the selected
policy is WB, and then invalidates the corresponding instruction-cache line.
The freeze prevents a stale instruction fetch between the data update and
I-cache invalidation.

APB writes and accesses to the internal QSPI, GPIO, and UART windows are
excluded from this sequence. There is no external multi-master coherence
protocol, snoop port, or cache-maintenance broadcast.

## MPU and MemManage

`m3_mpu` implements an eight-region PMSAv7 subset. It checks instruction
permissions/XN and data read/write permissions before cache or bus traffic,
selects the highest-numbered matching region, honors subregion disable bits,
and provides cacheable/bufferable/shareable/TEX attributes from either the
enabled region or the enforced default map.

MPU instruction and data violations set CFSR `IACCVIOL` or `DACCVIOL`. When
`SHCSR.MEMFAULTENA` is set and MemManage priority is eligible, the core enters
vector 4, raises `SHCSR.MEMFAULTACT`, and uses `SHCSR.MEMFAULTPENDED` during
the pending/stacking path. The stacked PC is the faulting instruction address.
Data faults capture the rejected access in `MMFAR` and set
`MMFSR.MMARVALID`; instruction-only faults clear `MMARVALID`.

If MemManage is disabled or priority-blocked, the fault escalates to
HardFault, sets `HFSR.FORCED`, and does not set normal MemManage active state.
For LDM/STM and LDRD/STRD, the MPU rechecks every beat, so `MMFAR` identifies
the exact rejected beat. Earlier completed beats are not rolled back; the
stacked PC restarts the incomplete instruction.

Derived stacking/unstacking MemManage faults (`MSTKERR`/`MUNSTKERR`), tail
chaining, late arrival, interruptible/continuable LDM/STM, and full fault
classification remain outside this subset.

## DWT, FPB, and Trace

The core handles DWT and FPB PPB windows internally. The DWT provides four
comparators with address masks, PC/data matching, read/write watchpoint
selection, sticky comparator match status, a cycle counter, and PC sampling.
A successful watched data transaction may request a halting-debug event when
`C_DEBUGEN` is active.

The FPB provides four version-2 comparators with halfword-granular
breakpoints and word-granular Code-to-SRAM remapping. MPU checks and
PC-relative calculations use the original architectural address; only the
external fetch address is remapped.

`DEMCR.TRCENA` enables a four-entry compact trace queue. Event kinds identify
instruction retire, exception entry/exit, watchpoint, FPB, and DWT events.
This is an observable event stream, not a commercial ETM/ITM/TPIU packet
protocol.

`DEMCR.VC_HARDERR`, `VC_MMERR`, and `VC_CORERESET` can halt at the matched
event when halting debug is enabled. Reset catch is implemented in the core,
but the SoC resets CoreDebug and the core together, so integrated reset catch
requires an external retained-debug-control mechanism.

## Debug Access

`m3_debug_unit` owns CoreDebug `DHCSR`, `DCRSR`, `DCRDR`, and `DEMCR` and
accepts a one-cycle halt/resume/step or register-transfer command. `DHCSR`
writes require the ARM debug key. Architectural register transfers are
accepted only while halted.

The SoC has one shared debug APB router fed by two sources:

- `dbg_*`, the legacy direct APB port for simulation and alternate
  integrations; and
- `m3_swj_dp`, which converts physical SWD or JTAG scans into an APB master.

The DAP owns the router while its `PSEL` is active; the legacy port then sees
no completion. The normalized debug address selects:

| Address range | Destination |
|---|---|
| `0xE000EDF0-0xE000EDFF` | `m3_debug_unit` CoreDebug registers |
| `0xE0001000-0xE0001FFF` | Core DWT PPB window |
| `0xE0002000-0xE0002FFF` | Core FPB PPB window |
| Other `0xE000E000-0xE000EFFF` | Core SCS/MPU PPB window |

Unmapped debug addresses return `PSLVERR`. The DAP implements DP bank zero,
one word-only APB MEM-AP, and sticky error reporting. It does not provide a
general system-memory AP or implement AP banking, byte/halfword transfers,
packed transfers, a ROM table, HABORT cancellation, or physical pin-sharing
circuitry. See [DAP_NOTES.md](DAP_NOTES.md) for the exact subset.

## Exceptions

Implemented priority selection covers NMI, HardFault, MemManage, SVCall,
PendSV, SysTick, and 16 external interrupts, subject to the implemented masks,
priority grouping, and priorities. Exception entry saves R0-R3, R12, LR,
return PC, and xPSR, reads the vector via VTOR, and enters Handler mode.
EXC_RETURN values F1/F9/FD are accepted for the basic no-FP frame.

Tail chaining, late arrival, interruptible/continuable LDM/STM, derived
stacking/unstacking faults, and full fault classification remain outside this
subset.

## Verification Policy

The design must preserve architectural state across stalls and faults, avoid
duplicate side effects, and use only synthesizable Verilog-2001/2005. Tests use
variable-latency memory, AXI/APB wait states, burst errors, associative/LRU
conflicts, dirty writebacks, maintenance, MPU/default-map faults, halting
debug, FPB remap, DWT watches, vector catch, compact trace, and physical
SWD/JTAG scans, UART serial framing/FIFO boundaries, QSPI lane and clock
modes, and GPIO atomic-register behavior. `make lint` elaborates both
integration roots explicitly.
The test entry points and coverage are documented in [TESTING.md](TESTING.md).
