# M3E-1 Simulation Guide

## Toolchain

The repository is tested with Icarus Verilog 12 under Ubuntu/WSL:

```bash
sudo apt-get update
sudo apt-get install iverilog
```

No FPGA toolchain is required.

## Test Commands

Run the complete regression:

```bash
make test-regression
```

Run only leaf-module tests:

```bash
make test-unit
```

Run only the original bounded smoke simulation:

```bash
make test-smoke
```

`make test` runs the unit tests, smoke test, and program regression. Every
runner exits non-zero if a simulator fails, an output contains X/Z where the
test forbids it, or a test does not print its explicit `PASS:` marker.

## Memory Model

`sim/m3_memory_model.v` provides independent instruction and data ports with:

- configurable wait states;
- little-endian 32-bit aligned word reads;
- byte-lane write strobes;
- byte, halfword, and word transaction extraction;
- optional injected failures;
- byte-oriented hex images loaded with `$readmemh`.

The bus controller presents aligned word addresses with `data_wstrb` selecting
the addressed byte lanes. A requester holds address, write data, and strobes
stable until `ready` or `error`.

## Regression Layers

Leaf tests:

- exhaustive 16-bit decoder walk and directed Thumb-2 decoding;
- ALU arithmetic/flags/shift boundaries;
- signed and unsigned multiply and iterative divide;
- register file, banked SP, PSR, IT state, address unit, and bus controller;
- NVIC, SysTick, SCB, and exception arbiter.

Integrated programs:

- reset vector fetch and scalar arithmetic;
- word memory and UMULL high/low writeback;
- byte/halfword subword memory and register-offset LDRB;
- Thumb-2 STR.W/LDR.W with negative pre-indexed writeback;
- LDRD/STRD dual-word load and store;
- BL/BX, PUSH/POP, and return-to-caller behavior;
- IT/EQ and IT/NE conditional execution;
- SVC stacking, vector fetch, handler execution, and EXC_RETURN;
- exception return through LDR to PC;
- external IRQ enable through the PPB, level assertion, and return;
- HardFault entry from an undefined instruction;
- LDREX/STREX success, monitor consumption, and failed-store status.

## Debugging

Several program tests accept a `+TRACE` plusarg:

```bash
vvp sim/out/tb_root_irq.vvp +TRACE
```

The smoke test accepts:

```text
+MEMFILE=<path>
+MAX_CYCLES=<decimal>
+RESET_CYCLES=<decimal>
+EXPECT_FETCH_ADDR=<hex>
+FAIL_ON_LOCKUP=0|1
```

Use `bash scripts/lint_rtl.sh` for a warning-enabled Icarus syntax and
elaboration check.

## Coverage Limits

The regression is deterministic and directed. It is not yet a randomized
architectural reference-model comparison. See `COMPATIBILITY.md` for explicitly
unsupported or non-optimized behaviors.

