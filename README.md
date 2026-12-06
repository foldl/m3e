# Cortex-M3 Educational Core

A readable Verilog implementation of an ARMv7-M Cortex-M3-compatible integer
core and an integrated simulation SoC. The project targets architectural
behavior, not exact Cortex-M3 pipeline timing.

The current M3E-2 implementation includes:

- Thumb and Thumb-2 instruction decode, scalar ALU, shifts, multiply, and
  iterative divide
- register file, banked stack pointers, APSR/xPSR, and IT state
- reset-vector boot through a halfword-accurate instruction fetch unit
- byte, halfword, word, exclusive, and multiple-register memory paths
- SVC, external IRQ, HardFault, stacking, and EXC_RETURN
- NVIC, SysTick, SCB, and PPB system-control paths
- 256-byte direct-mapped instruction and data caches, enabled through
  `CCR.IC`/`CCR.DC`
- an eight-region PMSAv7 MPU subset with permission, execute-never, overlap,
  alias-register, and memory-attribute checking
- halting debug with CoreDebug control and architectural register access over a
  debug APB port
- `cortex_m3_soc`, with independent instruction/data AXI4-Lite masters, an
  external APB master, and a separate debug APB slave

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for the core and SoC
interfaces, [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md) for the exact
supported/deferred boundary, and [docs/M3E-2_PLAN.md](docs/M3E-2_PLAN.md) for
the M3E-2 delivery record.

## Requirements

- Icarus Verilog 12 or later, including `vvp`
- Bash and `make` for the test scripts

On Windows, the easiest setup used by this repository is Ubuntu under WSL:

```bash
sudo apt-get update
sudo apt-get install iverilog
```

The local `runtime/` directory is kept on disk for future development but is
intentionally ignored by Git.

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

Run warning-enabled Icarus syntax and integration-top elaboration checks with:

```bash
make lint
```

On Windows without native Icarus, `.\scripts\run_tests.ps1` delegates to
`make test` in Ubuntu WSL. If native `iverilog` and `vvp` are available, that
PowerShell helper runs only the smoke simulation.

The scripts print a clear PASS/FAIL result and return a non-zero status on
failure.

## Source Layout

| Path | Purpose |
|---|---|
| `docs/` | specifications, plan, architecture, coverage, and test docs |
| `rtl/cortex_m3_core.v` | reusable processor core with ready/error memory ports |
| `rtl/cortex_m3_soc.v` | M3E-2 SoC wrapper with caches, MPU, debug, AXI4-Lite, and APB |
| `rtl/core/` | fetch, decode, datapath, register, and bus modules |
| `rtl/subsystem/` | NVIC, SysTick, SCB, and exception support |
| `rtl/cache/` | instruction and data caches |
| `rtl/memory/` | PMSAv7 MPU |
| `rtl/debug/` | CoreDebug APB unit and core-debug control |
| `rtl/bus/` | AXI4-Lite and APB adapters |
| `sim/` | unit and program-level testbenches |
| `scripts/` | simulation runners and test images |

## Design Policy

The RTL favors clear architectural behavior over reproducing the commercial
Cortex-M3's exact pipeline timing. Memory is variable latency, every request
holds its attributes stable until completion, and instructions are committed at
architectural boundaries. FPGA synthesis, timing closure, trace/debug-access-port
transport, breakpoints/watchpoints, and fuller cache/MPU/debug features remain
outside the current implementation.

