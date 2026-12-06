# Verilog Coding Style

## Purpose

The RTL is an educational implementation first and an optimized hardware design
second. A reader who understands digital logic and the ARMv7-M manual should be
able to follow each operation from decode to architectural state update.

## Language and Portability

- Write synthesizable Verilog-2001/2005.
- Do not use SystemVerilog-only types, assertions, classes, packages, or
  `always_comb`.
- Testbenches may use Verilog tasks and file I/O but must also remain compatible
  with Icarus Verilog.
- Use ANSI ports:

```verilog
module m3_example (
    input  wire        clk,
    input  wire        reset_n,
    input  wire [31:0] operand_a,
    output reg  [31:0] result
);
```

## Naming

- Modules: `m3_<function>`, for example `m3_alu`.
- Signals: lowercase with underscores.
- Registered signals: usually end in `_q`; next-state signals end in `_d`.
- Active-low signals: end in `_n`.
- Booleans: names should read as predicates, for example `is_load`,
  `carry_in`, `exception_pending`.
- Parameters and local constants: `UPPER_SNAKE_CASE`.
- Use `localparam` for controller states and constants.
- Define shared instruction encodings once in `cortex_m3_encoding.vh`. Include
  it inside each consuming module rather than copying `localparam` blocks.

## Sequential and Combinational Logic

- One always block should update one logical piece of state or compute one
  coherent combinational result.
- Use `always @(posedge clk or negedge reset_n)` for sequential logic.
- Use `always @*` for combinational logic.
- Assign every combinational output on every path. Never allow a latch.
- Keep reset values explicit and deterministic.
- Do not mix blocking and nonblocking assignments in one always block.
- Prefer a named next-state value over assignments scattered through a state
  machine.

## Datapath Rules

- Make bit widths explicit.
- Avoid relying on context-determined widths for subtle arithmetic.
- Separate the carry into an addition so flag behavior is obvious.
- Implement shifts with explicit zero-fill or sign-fill control.
- Keep multiplication and division in their own modules.
- Use saturating operations in a dedicated module or clearly named helper.
- Treat register 15 as PC and fetch it through the architectural PC path, not as
  ordinary storage in the register file.

## Comments

Comments should explain **why** a rule exists, especially when the hardware is
constrained by ARM behavior. Useful examples:

```verilog
// ARMv7-M treats a shift count of zero differently for LSR and ASR.
// The decoder normalizes it to 32 here so the datapath has one rule.
```

Avoid comments that merely restate code:

```verilog
// Add a and b
sum = a + b;
```

For each state machine, add a short block comment describing its operating
states and invariants. For exception transitions, cite the relevant ARM manual
section in a concise source comment.

## Interface Discipline

- All memory transactions use the same ready/valid convention:
  `req` is held asserted until `ready` or `error`.
- A requester must not change address, write data, or write strobes while a
  transaction is outstanding.
- No module may assume zero-latency memory.
- Read data is sampled only when `ready` is asserted.
- Faults must be returned with precise architectural consequences.

## Test Style

- Every failure message states expected and actual values.
- Test zero, maximum, minimum, and sign-boundary cases.
- For signed operations, include both positive and negative operands.
- For shifts, test counts 0, 1, 31, 32, and values above 32.
- For memory, test subword writes and alignment behavior.
- Keep unit tests deterministic and independent of wall-clock time.

