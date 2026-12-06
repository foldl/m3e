# Debug Subsystem Notes

## Scope

The M3E-2 debug subsystem implements a minimal halting-debug path. It provides
the CoreDebug control registers and debug access to the architectural core
registers. It does not implement DWT trace, watchpoints, ETM, ITM, FPB
remapping, DebugMonitor exception delivery, vector catch, or a physical
SWD/JTAG Debug Access Port transport.

Source:

- `rtl/debug/m3_debug_unit.v`
- debug hooks in `rtl/cortex_m3_core.v`
- debug APB slave in `rtl/cortex_m3_soc.v`
- `sim/debug/tb_m3_debug_unit.v`
- `sim/tb_root_debug.v`

`sim/debug/tb_root_debug.v` is the canonical integrated debug bench.
`sim/tb_root_debug.v` is retained only as a compatibility include for the
former path.

## APB Register Map

The debug unit is an APB slave. Address comparisons use `PADDR[11:0]`, allowing
the SoC to place it at the ARM CoreDebug base while retaining a compact
implementation.

| Offset | Register | Behaviour |
|---|---|---|
| `0xDF0` | DHCSR | Status and key-protected halt/step/resume control |
| `0xDF4` | DCRSR | Core-register transfer selector; write-only |
| `0xDF8` | DCRDR | Core-register data temporary |
| `0xDFC` | DEMCR | Trace, monitor, and vector-catch control subset |

DHCSR writes require `DBGKEY = 0xA05F`; other writes are ignored. Access to
DCRSR while the core is running does not start a transfer and returns an APB
error.

## Core Transfer Sequence

1. Write the data word to DCRDR.
2. Write DCRSR with REGSEL and REGWnR.
3. The debug unit asserts `reg_access_valid`.
4. The core asserts `core_reg_ready` and performs or returns the transfer.
5. DHCSR.S_REGRDY becomes one after the transfer.
6. Read DCRDR for a register-read operation.

Supported selectors:

| REGSEL | Register |
|---|---|
| `0x00`-`0x0C` | R0-R12 |
| `0x0D` | Current SP |
| `0x0E` | LR |
| `0x0F` | Debug return address / PC |
| `0x10` | xPSR |
| `0x11` | MSP |
| `0x12` | PSP |
| `0x14` | Packed CONTROL, FAULTMASK, BASEPRI, PRIMASK |

## Core Halt Rules

- A halt request is accepted at an instruction boundary.
- If a memory or divide operation is active, the halt remains pending until
  the core returns to `CORE_READY`.
- Instruction fetch is paused while halted or halt-pending.
- The core does not accept or execute a new instruction while halted.
- A DCRSR transfer is accepted only while halted.
- Resume clears halt and step state.
- Step releases one instruction and re-enters Debug state after its completion.

## Current Limits

- DCRSR while running returns a PSLVERR; a full DAP may instead choose to defer
  the transfer.
- DEMCR monitor/trace/vector-catch fields are exposed as storage only and are
  not wired into exception selection.
- FPB breakpoints and DWT watchpoints are deferred.
- Debug register access cannot modify individual xPSR field masks beyond the
  architecturally writable bits enforced by `m3_psr`.
- The SoC debug port is an APB slave, not an SWD/JTAG DAP implementation.

