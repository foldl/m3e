# Scalar Datapath Notes

## `m3_alu`

`rtl/core/m3_alu.v` is combinational and has the following interface:

```verilog
module m3_alu (
    input  wire [31:0] operand_a,
    input  wire [31:0] operand_b,
    input  wire [4:0]  alu_operation,
    input  wire        invert_operand_a,
    input  wire        invert_operand_b,
    input  wire        carry_in,
    input  wire        shift_enable,
    input  wire [1:0]  shift_type,
    input  wire [5:0]  shift_amount,
    input  wire        shift_rrx,
    input  wire [4:0]  current_flags_nzcvq,
    output reg  [31:0] result,
    output reg  [31:0] shifted_value,
    output reg         shifted_carry,
    output reg  [4:0]  flags_nzcvq
);
```

Operation codes:

| Value | Operation |
|---:|---|
| 0 | ADD |
| 1 | SUB |
| 2 | ADC |
| 3 | SBC |
| 4 | RSB (`operand_b - operand_a`) |
| 5 | AND |
| 6 | ORR |
| 7 | EOR |
| 8 | MOV |
| 9 | MVN |
| 10 | CMP |
| 11 | CMN |
| 12 | TST |
| 13 | BIC |
| 14 | ORN |
| 15 | pass-through |

Shift types are `0=LSL`, `1=LSR`, `2=ASR`, and `3=ROR`.
`flags_nzcvq[4:0]` uses the same `{N,Z,C,V,Q}` packing as
`xPSR[31:27]`. The caller applies these flags only when the instruction
updates APSR.

Important behavior:

- ADC includes `carry_in`; SBC subtracts `1 - carry_in`.
- SUB/SBC/CMP use C as not-borrow, matching ARMv7-M.
- Arithmetic updates N, Z, C, and V.
- Logical operations update N and Z, take C from a nonzero shift, and preserve
  V; Q is always preserved.
- LSL/LSR/ASR handle counts 0, 1-31, 32, and greater than 32.
- RRX uses `{carry_in, operand_b[31:1]}`.
- Operand inversion occurs before the shifter and supports generic
  MVN/BIC/ORN datapath selection.

## `m3_multiplier`

`rtl/core/m3_multiplier.v` is combinational:

```verilog
module m3_multiplier (
    input  wire [31:0] operand_a,
    input  wire [31:0] operand_b,
    input  wire        signed_mode,
    input  wire        accumulate,
    input  wire        subtract_accumulator,
    input  wire [31:0] accumulator_low,
    input  wire [31:0] accumulator_high,
    output reg  [31:0] product_low,
    output reg  [31:0] product_high,
    output reg  [63:0] product,
    output reg  [31:0] result_low,
    output reg  [31:0] result_high,
    output reg  [63:0] result
);
```

`product` is the selected signed or unsigned 64-bit product.
`result` is `product` or `product +/- {accumulator_high, accumulator_low}`.
The low 32 bits support MUL/MLA/MLS; the full result supports
SMULL/UMULL/SMLAL/UMLAL.

## `m3_divider`

`rtl/core/m3_divider.v` is a 32-cycle iterative divider:

```verilog
module m3_divider (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        start,
    input  wire        signed_mode,
    input  wire [31:0] numerator,
    input  wire [31:0] denominator,
    output reg         busy,
    output reg         done,
    output reg  [31:0] quotient,
    output reg  [31:0] remainder,
    output reg         divide_by_zero,
    output reg         signed_overflow
);
```

The core pulses `start` when `busy=0`. Results and `done` are valid together
for one cycle. Division by zero produces quotient zero, remainder equal to the
original numerator, and asserts `divide_by_zero`. Signed `INT_MIN / -1`
produces `0x8000_0000`, remainder zero, and asserts `signed_overflow`.
Signed division truncates toward zero; the remainder has the numerator's sign.

## Tests

Icarus Verilog 12 passes:

```text
PASS: m3_alu
PASS: m3_multiplier
PASS: m3_divider
```

Commands used:

```bash
iverilog -g2005 -Wall -o /tmp/tb_alu.out rtl/core/m3_alu.v sim/tb_m3_alu.v
vvp /tmp/tb_alu.out
iverilog -g2005 -Wall -o /tmp/tb_mult.out rtl/core/m3_multiplier.v sim/tb_m3_multiplier.v
vvp /tmp/tb_mult.out
iverilog -g2005 -Wall -o /tmp/tb_div.out rtl/core/m3_divider.v sim/tb_m3_divider.v
vvp /tmp/tb_div.out
```

## Remaining Gaps

- Saturation, bitfield, byte-reversal, RBIT, and CLZ are decoder outputs but
  are expected to be selected in the top-level execute/result mux.
- Multiplier latency is one combinational cycle; the divider is iterative.
- The ALU does not apply flags directly to `m3_psr`; integration controls
  `alu_flags_write`.

