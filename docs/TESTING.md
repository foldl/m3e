# M3E-2 Simulation Guide

## Toolchain

The repository is tested with Icarus Verilog 12 and `make` under
Ubuntu/WSL/Linux:

```bash
sudo apt-get update
sudo apt-get install iverilog make
```

No FPGA toolchain is required.

## Commands

Run the complete unit, smoke, and program regression:

```bash
make test
```

The component targets are:

```bash
make test-unit
make test-smoke
make test-regression
```

`make test-unit` runs the directed leaf/subsystem tests. `make test-smoke`
runs the bounded `tb_cortex_m3_core` smoke simulation. `make test-regression`
runs the full `scripts/run_regression.sh` list, including the unit tests,
program-level tests, debug/MPU tests, and the cached AXI/APB plus shared-memory
coherence SoC programs.

Run warning-enabled Icarus syntax and elaboration checks with:

```bash
make lint
```

The lint target elaborates the collected RTL, then explicitly elaborates
`cortex_m3_core` and `cortex_m3_soc`.

On Windows without native Icarus, `.\scripts\run_tests.ps1` delegates to
`make test` in Ubuntu WSL. With native `iverilog`/`vvp`, that helper currently
runs the smoke simulation only.

## Memory and Bus Models

The testbenches use:

- `sim/m3_memory_model.v`: independent ready/error instruction/data ports,
  configurable wait states, little-endian byte lanes, injected errors, and a
  warning-free loader for byte-per-line hex files with optional `@address`
  directives;
- `sim/m3_axi_memory_model.v`: AXI4-Lite memory with wait states and
  byte-strobe writes, using the same hex-image loader;
- `sim/m3_axi_shared_memory_model.v`: shared instruction/data AXI memory for
  cache-coherence tests;
- `sim/m3_apb_test_reg.v`: simple immediate-response APB register used by the
  SoC integration test.

APB wait-state and `PREADY`/`PSLVERR` coverage is provided by the directed
bridge test rather than by the SoC's one-register peripheral model.

The core-side memory contract holds request address, write data, and strobes
stable until `ready` or `error`. AXI writes handshake AW and W independently
and complete on B; AXI reads complete on R. APB requests remain stable through
SETUP and ACCESS.

## Unit Coverage

The `make test-unit` flow covers:

- register file, PSR, IT state, address generation, fetch, bus controller,
  decoder, ALU, multiplier, and divider;
- NVIC, SysTick, SCB, exception arbiter, and SCS;
- CoreDebug register/control unit;
- instruction and data caches, including hit/miss, bypass, wait states,
  invalidation, write-through, partial writes, and error propagation;
- PMSAv7 MPU register/alias behavior, overlap priority, subregions, XN,
  permissions, background access, and memory attributes;
- AXI4-Lite and APB adapters, including wait/error behavior.

## Integrated Program Coverage

The regression includes the M3E-1 instruction and exception programs plus:

- halting debug: DHCSR key handling, halt, architectural register read/write,
  single-step, and resume;
- MPU data fault, CFSR fault status, and HardFault entry;
- cached AXI memory and external APB access in one SoC program;
- shared instruction/data AXI memory with data-cache write-through and
  instruction-cache invalidation for a self-modifying-code sequence;
- existing reset, arithmetic, subword/Thumb-2 memory, LDRD/STRD, call-stack,
  IT, SVC, IRQ, SysTick, exclusive, HardFault, and EXC_RETURN tests.

The regression also selects the additional MPU verification benches:

- `sim/tb_root_mpu_instr.v` with `tests/mpu_instr_fault.hex` verifies an
  instruction-side XN violation, CFSR `IACCVIOL`, and HardFault entry;
- `sim/tb_m3_soc_mpu_fault.v` verifies a rejected SoC data access sets backend
  fault status and produces no AXI or APB transaction.

The M3E-2 cache, debug, MPU, and SoC programs pass in the selected regression.
The complete `make test` result spans the legacy programs as well, so use that
target as the authoritative full-suite status.

## Debugging

Several program tests accept a `+TRACE` plusarg:

```bash
vvp sim/out/tb_root_irq.vvp +TRACE
```

CoreDebug accesses use the SoC debug APB port and the register offsets
documented in [DEBUG_NOTES.md](DEBUG_NOTES.md). The SoC peripheral APB
aperture used by integration tests is `0xE0040000-0xE00FFFFF`.

The smoke test accepts:

```text
+MEMFILE=<path>
+MAX_CYCLES=<decimal>
+RESET_CYCLES=<decimal>
+EXPECT_FETCH_ADDR=<hex>
+FAIL_ON_LOCKUP=0|1
```

## Coverage Limits

The regression is deterministic and directed; it is not a randomized
architectural reference-model comparison. It does not cover AXI bursts/IDs,
multi-master cache coherence, a physical SWD/JTAG DAP, trace, breakpoints, or
full MemManage exception delivery. See [COMPATIBILITY.md](COMPATIBILITY.md) for
the complete supported/deferred boundary.
