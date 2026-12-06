# Cortex-M3 Educational Core

A readable Verilog implementation of an ARMv7-M Cortex-M3-compatible integer
core. The design is driven only by the two specifications in `docs/`.

The project now has a working M3E-1 baseline:

- Thumb and Thumb-2 instruction decode
- scalar ALU, shifts, multiply, and iterative divide
- register file, banked stack pointers, APSR/xPSR, and IT state
- reset-vector boot through a halfword-accurate instruction fetch unit
- byte, halfword, word, exclusive, and multiple-register memory paths
- functional wait-state-ready external memory interfaces
- SVC, external IRQ, HardFault, stacking, and EXC_RETURN
- NVIC, SysTick, SCB, and PPB system-control paths

See [docs/PLAN.md](docs/PLAN.md) for the staged plan,
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the interface contract, and
[docs/COMPATIBILITY.md](docs/COMPATIBILITY.md) for supported and deferred
features.

## Requirements

- Icarus Verilog 12 or later, including `vvp`
- Bash and `make` for the test scripts

On Windows, the easiest setup used by this repository is Ubuntu under WSL:

```bash
sudo apt-get update
sudo apt-get install iverilog
```

## Run Tests

From a Bash or WSL shell at the repository root:

```bash
make test-unit
make test-smoke
```

Or run the full unit, smoke, and program regression:

```bash
make test
```

On Windows, `.\scripts\run_tests.ps1` runs that same full regression through
the Ubuntu WSL installation.

The scripts print a clear PASS/FAIL result and return a non-zero status on
failure.

## Source Layout

| Path | Purpose |
|---|---|
| `docs/` | specifications, plan, architecture, coverage, and test docs |
| `rtl/cortex_m3_core.v` | top-level integrated processor |
| `rtl/core/` | fetch, decode, datapath, register, and bus modules |
| `rtl/subsystem/` | NVIC, SysTick, SCB, and exception support |
| `sim/` | unit and program-level testbenches |
| `scripts/` | simulation runners and test images |

## Design Policy

The RTL favors clear architectural behavior over reproducing the commercial
Cortex-M3's exact pipeline timing. Memory is variable latency, every request
holds its attributes stable until completion, and instructions are committed at
architectural boundaries. FPGA synthesis, timing closure, and board integration
are intentionally deferred.

