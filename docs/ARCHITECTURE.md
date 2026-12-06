# M3E-2 Architecture

## Scope

M3E-2 extends the readable M3E-1 integer core with caches, an MPU subset,
halting debug, and a bus-oriented SoC wrapper. It preserves the core's simple
request/completion memory contract so the core remains usable without the SoC
and so RTL remains easier to study than the commercial r2p0 pipeline.

There are two integration levels:

- `rtl/cortex_m3_core.v` contains the processor, internal SCS/PPB, MPU checking,
  exception logic, and debug hooks.
- `rtl/cortex_m3_soc.v` instantiates the core with caches, AXI4-Lite masters,
  the external APB bridge, and the debug APB slave.

Exact cycle timing, branch prediction, trace, floating point, and the full
ARMv7-M debug architecture are not targets.

## Cortex-M3 Core Interface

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

    output wire        sleep,
    output wire        lockup,
    output wire        fault,
    output wire        core_halted,
    output wire        core_retired,
    output wire        core_reg_ready,
    output wire [31:0] core_reg_read_data,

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
- PPB accesses in `0xE000E000-0xE000EFFF` are handled internally and do not
  appear on the external data port.
- The SoC wrapper may attach caches and bus adapters to these ports.

The debug-control channel is not a Debug Access Port. It accepts one-cycle
halt/resume/step commands and a register-transfer request from
`m3_debug_unit`. `debug_reg_selector` selects R0-R12, SP, LR, PC, xPSR, MSP,
PSP, or the packed special-register word.

The cache-attribute outputs come from the MPU/default map. `icache_enable` and
`dcache_enable` are `CCR.IC` and `CCR.DC`; both cache enables are zero at reset.

## SoC Interface

`cortex_m3_soc` exposes:

| Interface | Signals | Behavior |
|---|---|---|
| Clock/reset | `clk`, `reset_n` | Single synchronous domain, active-low reset |
| Interrupt/event | `irq[15:0]`, `event_in` | External IRQ inputs and event wake hook |
| Instruction AXI4-Lite master | `m_axi_i_*` | Read-only AXI4-Lite master fed by instruction-cache fills/bypasses |
| Data AXI4-Lite master | `m_axi_d_*` | Read/write AXI4-Lite master fed by data-cache fills/write-through/bypasses |
| External APB master | `m_apb_*` | 32-bit APB master with address, write data, byte strobes, and `PREADY`/`PSLVERR` |
| Debug APB slave | `dbg_*` | Separate CoreDebug APB port; ignores upper address bits when selecting `DHCSR/DCRSR/DCRDR/DEMCR` |
| Status | `sleep`, `lockup`, `fault`, `core_halted` | Core execution/status visibility |
| Memory attributes | `instr_cacheable`, `data_cacheable`, `data_bufferable`, `data_shareable` | MPU/default-map attributes for integration and test visibility |

Each AXI4-Lite master supports one outstanding transaction. AW and W are
independent channels; writes complete on B and reads on R. There are no AXI
IDs, bursts, write interleaving, or multiple outstanding transactions.

The external APB aperture is `0xE0040000-0xE00FFFFF`. Internal SCS/MPU
registers remain at their architectural PPB addresses in
`0xE000E000-0xE000EFFF`. The debug port is separate from the peripheral APB
master so debugger traffic cannot contend with CPU peripheral traffic.

## Pipeline and Completion Model

The architectural pipeline has three logical stages:

1. **Fetch**: request and buffer instruction halfwords, join Thumb-2 halves,
   and redirect after control transfers or exceptions.
2. **Decode**: decode instructions, select operands, expand immediates, and
   evaluate conditions/IT state.
3. **Execute**: compute results, form addresses, access memory, write back, and
   update architectural state.

Variable-latency memory, divide, long multiply, and multiple/dual transfers use
explicit completion states while the front end holds the current instruction.
Exceptions and debug halts are recognized at instruction boundaries. Halt
requests wait for an active multi-cycle operation to reach a safe completion
point.

## Architectural State

- `r0_q` through `r12_q`: general-purpose registers.
- `sp_main_q` and `sp_process_q`: banked stack pointers.
- `lr_q` and `pc_q`: link register and architectural PC.
- `xpsr_q`: APSR and IPSR state; EPSR IT/Thumb state is maintained explicitly.
- `control_q`: Thread privilege and stack selection.
- `primask_q`, `faultmask_q`, `basepri_q`: exception masks.
- Exclusive monitor state for LDREX/STREX.
- Debug halt/step state and CoreDebug register access state.

Reset loads SP from vector word 0 and PC from vector word 1, setting Thumb state
from the vector's bit zero.

## M3E-2 Subsystems

### Caches

`m3_instruction_cache` and `m3_data_cache` are direct-mapped, 16-line,
four-word-line caches (256 bytes each). Cacheable instruction misses fill a
complete line; cacheable data reads allocate on miss. Data writes are
write-through and do not allocate. Non-cacheable/device accesses bypass the
storage arrays.

The SoC invalidates the instruction-cache line addressed by every successful
CPU data write. This provides the tested single-master self-modifying-code
path without an external coherence protocol or cache-maintenance broadcast.

### MPU

`m3_mpu` implements an eight-region PMSAv7 subset. It checks instruction
permissions/XN and data read/write permissions before cache or bus traffic,
selects the highest-numbered matching region, honors subregion disable bits,
and provides cacheable/bufferable/shareable/TEX attributes.

The register interface covers `MPU_TYPE`, `MPU_CTRL`, `MPU_RNR`, `MPU_RBAR`,
`MPU_RASR`, and alias pairs for regions 0-2. MPU violations set the relevant
CFSR bit and HFSR `FORCED`, then enter HardFault. Full MemManage exception
delivery is not implemented.

### Halting Debug

`m3_debug_unit` owns the CoreDebug register subset and is exposed as an APB
slave. Debug accesses use `DHCSR` (`0x0F0`), `DCRSR` (`0x0F4`), `DCRDR`
(`0x0F8`), and `DEMCR` (`0x0FC`) offsets. `DHCSR` writes require the ARM debug
key. Register transfer is available while halted; a running-core `DCRSR`
access returns `PSLVERR`.

Supported operations are halt, resume, single-step, and architectural register
read/write. FPB breakpoints, DWT watchpoints, trace, vector catch, DebugMonitor
delivery, and a physical SWD/JTAG transport are deferred.

### Buses

`m3_axi4lite_master` adapts one core-side request into AXI4-Lite. It preserves
AW/W independence, holds valid payloads until handshake, and maps non-OKAY
responses to the core-side error channel. `m3_apb_bridge` holds the request
through SETUP/ACCESS and maps `PSLVERR` to `error`.

## Exceptions

Implemented priority selection covers NMI, HardFault, SVCall, PendSV, SysTick,
and 16 external interrupts, subject to the implemented masks and priorities.
Exception entry saves R0-R3, R12, LR, return PC, and xPSR, reads the vector via
VTOR, and enters Handler mode. EXC_RETURN values F1/F9/FD are accepted for the
basic no-FP frame.

Tail chaining, late arrival, interruptible/continuable LDM/STM, full fault
classification, and MemManage exception delivery are not implemented.

## Verification Policy

The design must preserve architectural state across stalls and faults, avoid
duplicate side effects, and use only synthesizable Verilog-2001/2005. Tests use
variable-latency memory, AXI/APB wait states, cache invalidation, MPU faults,
and halting-debug sequences. `make lint` elaborates both integration roots
explicitly.
