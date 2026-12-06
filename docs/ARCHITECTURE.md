# M3E-1 Architecture Contract

## Scope

M3E-1 is a readable educational Cortex-M3-compatible core. It implements the
architectural behavior needed to run ordinary ARMv7-M base integer code. It does
not attempt to reproduce the exact cycle timing or optional debug, MPU, trace,
DSP, or floating-point units of a commercial Cortex-M3.

## Top-Level Interface

The top-level module is `cortex_m3_core`.

```verilog
module cortex_m3_core (
    input  wire        clk,
    input  wire        reset_n,

    // Instruction memory port.
    output wire        instr_req,
    output wire [31:0] instr_addr,
    input  wire [31:0] instr_rdata,
    input  wire        instr_ready,
    input  wire        instr_error,

    // Data memory port.
    output wire        data_req,
    output wire        data_we,
    output wire [31:0] data_addr,
    output wire [31:0] data_wdata,
    output wire [3:0]  data_wstrb,
    input  wire [31:0] data_rdata,
    input  wire        data_ready,
    input  wire        data_error,

    // Interrupt and power-control hooks.
    input  wire [15:0] irq,
    input  wire        event_in,
    output wire        sleep,
    output wire        lockup,
    output wire        fault
);
```

### Memory handshake

- A source asserts `*_req` with a stable address and write attributes.
- The source holds those values unchanged until `*_ready` or `*_error`.
- `*_rdata` is sampled only on the cycle where `*_ready` is asserted.
- `data_addr` is the aligned word containing the access, and `data_wstrb[i]`
  enables byte lane `i` for little-endian stores.
- Both memory ports return a naturally aligned 32-bit word containing the
  requested address. The front end and load path extract the required byte,
  halfword, or word.
- The top level exposes separate instruction and data ports. A board may connect
  both to a unified memory through a deterministic arbiter.

## Pipeline Model

The architectural pipeline has three logical stages:

1. **Fetch**: request and buffer instruction halfwords, detect 16-bit versus
   32-bit Thumb instructions, and redirect after a control transfer.
2. **Decode**: decode the instruction, select register operands, expand
   immediates, evaluate condition/IT state, and generate execution controls.
3. **Execute**: compute results, form addresses, request memory, apply writeback,
   and update architectural state.

Variable-latency memory may hold Execute in a completion state. Such a stall is
not a new architectural stage. Exceptions are recognized only at an instruction
boundary; partially completed multi-register transfers are restarted from a
safe checkpoint in M3E-1.

## Architectural State

- `r0_q` through `r12_q`: 32-bit general-purpose registers.
- `sp_main_q` and `sp_process_q`: banked stack pointers.
- `lr_q`: link register.
- `pc_q`: next instruction address, halfword aligned.
- `xpsr_q[31:0]`: APSR flags and current IPSR bits; EPSR state is maintained in
  explicit `it_state` and `thumb_state` registers.
- `control_q`: thread privilege and stack selection.
- `primask_q`, `faultmask_q`, `basepri_q`: exception masks.

All architectural registers are reset to deterministic values. PC begins at the
reset vector address after the reset sequence; SP is loaded from vector-table
word zero.

## Execute Group

The decoder's primary operation group is one of:

```text
OP_NOP, OP_MOV, OP_ADD, OP_SUB, OP_AND, OP_ORR, OP_EOR,
OP_ADC, OP_SBC, OP_RSB, OP_CMP, OP_TST, OP_MUL, OP_DIV,
OP_LSL, OP_LSR, OP_ASR, OP_ROR, OP_LOAD, OP_STORE,
OP_MULTI, OP_BRANCH, OP_EXCEPTION, OP_SYSTEM, OP_UNDEFINED
```

Sub-decoders select size, signedness, writeback, flags, condition, and special
register operations. The exact enum values live in `rtl/cortex_m3_defs.vh`.

## Exception Priority

Priority ordering follows ARMv7-M semantics:

1. Reset
2. NMI
3. HardFault
4. MemManage/BusFault/UsageFault via configurable enables
5. SVCall
6. PendSV/SysTick
7. External interrupts by configured priority and exception number

The exception controller presents one selected exception vector to the core.
Entry saves R0-R3, R12, LR, PC, and xPSR to the active stack, then updates mode,
SP bank, LR, PC, and IPSR. Return validates EXC_RETURN and reverses the update.

## Module Ownership

| Module | Responsibility |
|---|---|
| `m3_decoder` | Thumb length, instruction class, fields, immediates, legality |
| `m3_alu` | Arithmetic, logical, shifts, comparisons, APSR results |
| `m3_multiplier` | 32x32 low and 64-bit multiply results |
| `m3_divider` | Iterative signed/unsigned divide |
| `m3_regfile` | R0-R12, banked SP, LR, PC access |
| `m3_psr` | APSR, IPSR, EPSR, masks, mode and privilege state |
| `m3_exception_arbiter` | Standalone priority-selection primitive and tests |
| core exception FSM | Stacking, vector fetch, unstacking, EXC_RETURN |
| `m3_nvic` | 16 IRQ enable/pending/active/priority state |
| `m3_scb` | Standalone SCB register subset and fault-status logic |
| `m3_scs` | Integrated SCB, NVIC, SysTick, and PPB read/write path |
| `cortex_m3_core` | Pipeline sequencing and architectural integration |

## Timing and Verification Policy

The core is designed around the ARMv7-M architectural contract rather than the
commercial r2p0 timing. A functional implementation must still:

- preserve precise architectural state on a fault;
- not assume a memory response in the request cycle;
- avoid double side effects during stalls;
- return from exceptions with the correct stack and execution state.

Tests use a memory model with configurable wait states and optional fault
responses. Gate-level timing, synthesis constraints, and FPGA integration are
explicitly deferred.

