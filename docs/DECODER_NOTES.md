# Thumb/Thumb-2 Decoder

## Source

Implementation: `rtl/core/m3_decoder.v`

Directed testbench: `sim/tb_m3_decoder.v`

Shared operation encodings live in `rtl/cortex_m3_encoding.vh`. The decoder,
ALU, and core include that file inside their module bodies, keeping one source
of truth while remaining Verilog-2005 localparams.

Primary references:

- ARMv7-M Architecture Reference Manual, A5.2 and A5.3 for encoding trees.
- ARMv7-M Architecture Reference Manual, A5.3.2 for `ThumbExpandImm_C`.
- ARMv7-M Architecture Reference Manual, A7 instruction pages for register
  field meanings and special-case aliases.
- Cortex-M3 r2p0 Technical Reference Manual, Chapter 2 for the implemented
  instruction summary.

## Interface

The module is purely combinational. `instr_hw1` is the halfword at the current
PC. `instr_hw2` is the following halfword and is used only when `is_32bit` is
set.

### Instruction identity

| Signal | Meaning |
|---|---|
| `instr_len[1:0]` | Instruction length in halfwords: 1 or 2 |
| `is_32bit` | Asserted for a 32-bit Thumb-2 encoding |
| `op_group[5:0]` | Broad execution group from `cortex_m3_defs.vh` |
| `sub_op[7:0]` | Detailed operation selector for aliases and special forms |
| `illegal` | Encoding is architecturally undefined or malformed |
| `unpredictable` | Encoding is reserved/UNPREDICTABLE but has a defined fallback |
| `unsupported` | Recognized extension that M3E-1 does not execute |

`illegal` and `unsupported` are intentionally separate. An undefined encoding
raises a UsageFault. A recognized but unimplemented DSP, floating-point,
coprocessor, or debug form can use the architecture's unsupported-feature
handling and remains visible in verification.

### Register and immediate fields

| Signal | Meaning |
|---|---|
| `rd[3:0]` | Primary destination or load target |
| `rn[3:0]` | Base or first source register |
| `rm[3:0]` | Second source or register offset |
| `rs[3:0]` | Shift-amount register |
| `ra[3:0]` | Multiply accumulate input |
| `rt2[3:0]` | Second target/source, used by dual transfers and long multiply |
| `reglist[15:0]` | LDM/STM/PUSH/POP register list |
| `imm32[31:0]` | Expanded constant or signed branch offset |
| `imm_valid` | `imm32` is meaningful |
| `add_offset` | Immediate address/SP adjustment is positive |
| `shift_type[1:0]` | 0=LSL, 1=LSR, 2=ASR, 3=ROR |
| `shift_amount[5:0]` | Normalized shift count; may be 32 |
| `shift_by_reg` | Use `rs[7:0]` as the shift count |
| `setflags` | Encoding requests APSR N/Z/C/V update, subject to IT rules |
| `invert_operand_a` | Complement the first ALU operand |
| `invert_operand_b` | Complement the second ALU operand |
| `reg_write` | Instruction is expected to produce a register result |

For a register shift, the executor uses the low eight bits of the selected
register as the ARM shift amount; the decoder exposes the register number in
`rs`.

For a load/store register offset, the executor adds the register value after
the indicated `LSL` amount. For an immediate form, it adds or subtracts
`imm32`.

### Condition and branch fields

| Signal | Meaning |
|---|---|
| `condition[3:0]` | Explicit condition or IT first condition |
| `condition_valid` | `condition` is meaningful |
| `branch_kind[2:0]` | None, direct, conditional, CBZ, CBNZ, register, table |
| `branch_link` | BL/BLX writes the return address to LR |
| `branch_exchange` | BX/BLX or BLX immediate |
| `branch_table_halfword` | TBH rather than TBB |

`imm32` contains the displacement relative to the architectural PC value used
by the instruction. It is sign-extended for branch encodings.

Branch kind constants are private to the decoder and documented here:

| Value | Meaning |
|---|---|
| 0 | No branch |
| 1 | Direct branch |
| 2 | Condition-code branch |
| 3 | CBZ |
| 4 | CBNZ |
| 5 | Register branch, BX/BLX |
| 6 | TBB/TBH |

### Memory fields

| Signal | Meaning |
|---|---|
| `is_load`, `is_store` | Memory direction |
| `is_multiple` | LDM/STM/PUSH/POP |
| `is_dual` | LDRD/STRD |
| `is_exclusive` | LDREX/STREX family |
| `mem_size[1:0]` | Byte, halfword, or word |
| `mem_signed` | Sign-extend a byte/halfword load |
| `mem_unprivileged` | Unprivileged load/store variant |
| `address_mode` | Increment-after or decrement-before for multiple transfers |
| `pre_index` | Use the computed offset address |
| `post_index` | Write back the computed address after using the base |
| `writeback` | Update the base register |
| `literal_base` | Base is PC and requires architectural literal alignment |

`STREX` sets both `is_store` and `is_exclusive`; `reg_write` remains asserted
because successful/failed exclusivity reports status in `rd`.

### System fields

| Signal | Meaning |
|---|---|
| `system_operation[7:0]` | SVC, BKPT, MRS, MSR, CPS, hints, barriers, CLREX, UDF |
| `special_register[7:0]` | ARMv7-M `SYSm` field |
| `barrier_option[3:0]` | DSB/DMB/ISB option nibble |
| `it_mask[3:0]` | IT block mask |
| `it_first_condition[3:0]` | IT block first condition |

System operation constants currently occupy values `8'h01` through `8'h0F`
in this order: SVC, BKPT, MRS, MSR, CPS, NOP, YIELD, WFE, WFI, SEV, DSB, DMB,
ISB, CLREX, UDF.

### Data-processing extension fields

| Signal | Meaning |
|---|---|
| `bitfield_lsb[4:0]` | Bitfield extract/insert least-significant bit |
| `bitfield_width[4:0]` | Decoded width or saturation range |
| `multiply_signed` | Use signed multiply/divide semantics |
| `multiply_accumulate` | Accumulate an existing destination |
| `saturate_unsigned` | USAT rather than SSAT |
| `result_is_64bit` | Long multiply/divide form |

## Sub-operation IDs

The following values are returned in `sub_op`. Values not listed are reserved
for future expansion.

| Value | Meaning |
|---|---|
| `00` | Generic form, fully described by `op_group` |
| `01` | MOV register |
| `02` | MOV immediate |
| `03` | MVN |
| `04` | MOV with shift |
| `05` | RRX |
| `06` | SXTB |
| `07` | SXTH |
| `08` | UXTB |
| `09` | UXTH |
| `0A` | REV |
| `0B` | REV16 |
| `0C` | REVSH |
| `0D` | RBIT |
| `0E` | CLZ |
| `0F` | BFC |
| `10` | BFI |
| `11` | SBFX |
| `12` | UBFX |
| `13` | SSAT |
| `14` | USAT |
| `15` | MLA |
| `16` | MLS |
| `17` | MOVW |
| `18` | MOVT |
| `19` | ADR |
| `1A` | PUSH |
| `1B` | POP |
| `1C` | LDM |
| `1D` | STM |
| `1E` | LDRD |
| `1F` | STRD |
| `20` | TBB |
| `21` | TBH |
| `22` | SMULL |
| `23` | UMULL |
| `24` | SMLAL |
| `25` | UMLAL |
| `26` | CMN |
| `27` | TEQ |

## Current Coverage

Implemented 16-bit families:

- Immediate shifts, add/subtract, move, and compare.
- Register data processing, high-register add/compare/move, BX/BLX.
- Byte, halfword, word, signed, register-offset, immediate, SP-relative, and
  literal load/store forms.
- ADD PC/SP, ADR, PUSH/POP, LDM, sign/zero extension, CPS, CBZ/CBNZ, REV,
  REV16, REVSH, BKPT, IT, hints, conditional and unconditional branches,
  SVC, and UDF.

Implemented 32-bit families:

- Modified and plain binary immediate data processing.
- Shifted-register and common register data-processing forms.
- All MRS/MSR first-halfword forms used by ARMv7-M.
- Conditional/unconditional B.W, BL, BLX immediate, MRS, MSR, hints,
  CLREX, DSB, DMB, and ISB.
- LDM/STM, STREX/LDREX word, STRD/LDRD common immediate, TBB/TBH.
- Positive immediate, register-offset, and indexed word/byte/halfword
  load/store forms, including signed byte/halfword loads.
- MUL/MLA, SMULL/UMULL/SMLAL/UMLAL, SDIV, UDIV.
- CLZ, REV, REV16, REVSH, RBIT, common extension/bitfield aliases, MOVW,
  MOVT, and saturation controls.

## Known Gaps

These are intentionally not executable in the current decoder:

- Optional DSP parallel add/subtract, halfword multiply, select, and
  absolute-difference instructions. The decoder returns `unsupported`.
- Floating-point and coprocessor instructions. The decoder returns
  `unsupported` rather than pretending they are undefined integer forms.
- Debug hint option decoding beyond treating it as a hint.
- Full discrimination of every reserved ARMv7-M UNPREDICTABLE condition.
  The decoder reports the common reserved/unpredictable cases it can identify.
- Some rare long-multiply and dual/exclusive width encodings remain classified
  conservatively as unsupported pending executor support.

These gaps are recorded so the executor never silently executes a different
instruction than the assembler encoded.

## Verification

From the repository root in the configured WSL environment:

```sh
iverilog -g2005 -Wall -I rtl -s tb_m3_decoder \
  -o /tmp/tb_m3_decoder.vvp rtl/core/m3_decoder.v sim/tb_m3_decoder.v
vvp /tmp/tb_m3_decoder.vvp
```

Expected result:

```text
PASS: m3_decoder directed tests
```

The testbench includes:

- Directed tests for every major encoding family and special alias.
- Signed branch offsets and branch direction/kind checks.
- Load/store size, offset, register, exclusive, multiple, and table checks.
- MRS/MSR, hint, and barrier checks.
- Separation of unsupported extension encodings from undefined encodings.
- An exhaustive walk over all 65,536 possible 16-bit halfwords checking that
  each decode produces defined control outputs.
