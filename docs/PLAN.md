# Cortex-M3 Educational Core Plan

## Objective

Build a readable, synthesizable Verilog implementation of the Cortex-M3
programmer's model and ARMv7-M base Thumb instruction set. The source documents
are:

- `docs/ARMv7-M Architecture Reference Manual.pdf`
- `docs/Cortex-M3 Technical Reference Manual (r2p0).pdf`

FPGA-specific timing closure, vendor primitives, pin constraints, and
bitstream generation remain follow-on work. The implemented M3E-3 extension
adds precise MemManage delivery, associative write-back/write-through caches,
full AXI4 INCR cache traffic, DWT/FPB/trace integration, and physical SWD/JTAG
debug access to the SoC debug PPB.

## Compatibility Target

The first release, called **M3E-1**, targets:

- Single issue, in-order Thumb and Thumb-2 execution.
- The Cortex-M3 base integer instruction set: 16-bit Thumb and the required
  32-bit base instructions.
- 16 general-purpose/register roles: R0-R12, banked SP, LR, and PC.
- APSR, IPSR, EPSR, PRIMASK, FAULTMASK, BASEPRI, and CONTROL.
- Thread and Handler modes, privileged and unprivileged execution.
- Precise exceptions, vector fetch, stacking, unstacking, and EXC_RETURN.
- Reset, NMI, HardFault, SVCall, PendSV, SysTick, and 16 external interrupts.
- A simple ready/valid-style external instruction and data memory interface.
- Little-endian code and data.

Deliberate M3E-1 reductions and their current status:

- No branch predictor, store buffer, or speculative fetch.
- M3E-3 adds associative caches, MemManage vector 4, compact trace,
  FPB breakpoints, DWT watchpoints, and physical SWD/JTAG.
- No floating-point extension, DSP extension, or coprocessor execution.
- Cycle timing is functional, not gate-for-gate identical to ARM r2p0.
- The external bus may be Harvard or unified by wrapping the two ports.

The exact M3E-3 supported/limited boundary is maintained in
`docs/COMPATIBILITY.md`.

The implementation must execute architecturally valid Cortex-M3 code, report
unsupported features as faults, and document every remaining deviation.

## Design Rules

- Use synthesizable Verilog-2001/2005, not SystemVerilog-only syntax.
- Use one module per file and ANSI-style module ports.
- Keep clocked state and combinational decisions in separate always blocks.
- Represent controller states with named local parameters.
- Keep the datapath decomposed into decoder, ALU, shift, multiply/divide,
  register file, PSR, address, exception, and memory-control modules.
- Explain architectural intent and non-obvious hazards in comments.
- Unit-test each leaf module before trusting it in the integrated core.

## Work Plan

### Phase 0: Contract and scaffold

Status: complete when the plan, style guide, architecture contract, directory
layout, and baseline simulation entry points exist.

Deliverables:

- `docs/PLAN.md`
- `docs/ARCHITECTURE.md`
- `docs/CODING_STYLE.md`
- Stable top-level and leaf-module interfaces

### Phase 1: Instruction decoding and scalar datapath

Status: first parallel-agent milestone.

Work streams:

1. Thumb decoder:
   - recognize 16-bit and 32-bit instruction lengths;
   - decode opcode classes and register fields;
   - expand immediates, shifts, branch offsets, and condition fields;
   - reject undefined encodings.
2. Scalar execution:
   - ALU arithmetic, logical, comparison, carry, overflow, and APSR flags;
   - variable and immediate shifts;
   - multiply and signed/unsigned divide modules;
   - byte reversal, count-leading-zeros, bit-field operations, and saturation.
3. Foundation verification:
   - deterministic unit-testbench patterns;
   - simulation scripts;
   - test-case conventions and failure messages.

Acceptance:

- Leaf modules compile with warnings treated as errors where supported.
- Directed tests cover boundary values, signed cases, carries, overflows,
  shift counts above 31, divide by zero, and signed division overflow.
- Every implemented instruction encoding has a specification reference.

### Phase 2: Programmer's model and instruction execution

Work streams:

1. Register and status state:
   - R0-R12, LR, PC, banked SP, xPSR;
   - special register reads and writes;
   - privilege, mode, stack selection, and IT state.
2. Control flow:
   - conditional and unconditional branches;
   - BL, BLX, BX, CBZ/CBNZ, table branches;
   - PC-relative addressing and Thumb interworking checks.
3. Data movement:
   - load/store byte, halfword, and word;
   - signed loads, PC/SP-relative forms, pre/post-index and writeback;
   - LDM/STM, PUSH/POP;
   - alignment behavior and exclusive operations.

Acceptance:

- Directed instruction tests pass against a simple memory model.
- Register-write ordering is precise for every instruction class.
- Load-use and base-register hazards cannot corrupt architectural state.

### Phase 3: Exceptions, SCS, NVIC, and SysTick

Work streams:

1. Exception controller:
   - priority selection and masking;
   - entry, return, tail-chaining, and late arrival policy;
   - xPSR, PC, LR, and R12-R3 stacking and unstacking;
   - EXC_RETURN validation and fault escalation.
2. System control:
   - VTOR, ICSR, AIRCR reset handling, SCR, CCR, SHPR, SHCSR, fault status,
     and fault address registers;
   - CPUID and feature registers.
3. Interrupt subsystem:
   - 16 external interrupt enable/pending/active/priority state;
   - pulse and level interrupt behavior;
   - SysTick counter and exception request.

Acceptance:

- Reset sequence fetches initial SP and reset vector from the vector table.
- Nested interrupt tests cover preemption, priority ties, masking, and return.
- A fault during exception entry produces the architectural HardFault behavior.
- SCS register reads and writes are covered by directed tests.

### Phase 4: Integration and regression

Work streams:

1. Integrate the three-stage front end, decode, execute path, and memory
   controller with a documented ready/valid handshake.
2. Add a simple memory model that supports byte, halfword, and word writes.
3. Add program-level tests for arithmetic loops, function calls, interrupts,
   stack overflow detection, and fault paths.
4. Run static checks for latches, unsupported constructs, and accidental
   combinational loops.
5. Publish an instruction coverage matrix tied to the ARMv7-M manual.

Acceptance:

- All M3E-1 tests pass in a freely reproducible simulator.
- `make test` (or the platform-equivalent script) runs the full regression.
- No lint warnings remain for the synthesizable RTL subset.

### Phase 5: Later hardware bring-up

Not part of M3E-1:

- FPGA target selection and clock/reset integration.
- AHB-Lite or vendor-memory adapters.
- Timing closure and resource optimization.
- JTAG/SWD, trace, MPU, caches, branch prediction, DSP extension, and floating
  point.

## Agent Ownership

Agents work only inside their assigned file set to minimize conflicts:

1. Decoder agent: `rtl/core/m3_decoder.v`, decoder tests, and encoding notes.
2. Datapath agent: `rtl/core/m3_alu.v`, `rtl/core/m3_multiplier.v`,
   `rtl/core/m3_divider.v`, and their tests.
3. Foundation agent: simulation harness, memory model, lint scripts, and test
   conventions.

The primary agent owns shared interfaces, integration, exception/NVIC work, and
final verification. New agents receive the current interface contract rather
than modifying it silently.

## Definition of Done

M3E-1 is complete when:

- The documented compatibility matrix contains no untested mandatory item.
- The integrated core passes directed and program-level simulation tests.
- Exceptions and interrupt returns preserve architecturally visible state.
- Every public interface and non-obvious state transition is documented.
- No FPGA- or vendor-specific source is required to simulate the core.
- Remaining unimplemented architectural extensions are explicit, enumerated,
  and fault-reporting.

## Current Status

The M3E-4 baseline is integrated:

- Phase 0 is complete.
- Phase 1 is complete for the documented base decoder and scalar datapath.
- Phase 2 is complete for the tested register, branch, stack, load/store,
  multiply/divide, IT, and system-instruction paths.
- Phase 3 has reset, SVC, external IRQ, HardFault, stacking, unstacking,
  EXC_RETURN, NVIC, SysTick, and the SCS register subset working. Tail-chain
  optimization, late-arrival handling, interrupt-continuable LDM/STM, and
  return through POP-to-PC remain follow-on work.
- Phase 4 has directed leaf tests plus integrated ALU/memory/call/IT/exception,
  debug, MPU, cached AXI/APB, and shared-memory coherence programs.
- M3E-2 added the eight-region PMSAv7 MPU subset, halting debug/CoreDebug, and
  the initial SoC integration.
- M3E-3 replaces the direct-mapped/WT cache baseline with two-way LRU I/D
  caches, WB-WA and WT policies, dirty-line bursts, maintenance, and ordered
  coherence.
- M3E-3 adds full AXI4 INCR masters with one-bit IDs, precise MemManage
  delivery, DWT/FPB/trace and vector catch, and physical SWD/JTAG through
  CoreDebug, DWT/FPB, and SCS.
- M3E-4 adds an APB FIFO UART, an AXI single/dual/quad SPI controller, and a
  32-pad AXI GPIO with CPU-level routing and cache-bypass verification.
- Phase 5 remains intentionally deferred.

Use `make test` for the complete regression and `make lint` for warning-enabled
elaboration. Full supported/deferred details are maintained in
`docs/COMPATIBILITY.md`.

