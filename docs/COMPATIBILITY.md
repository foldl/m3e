# M3E-4 Compatibility Matrix

This matrix records the implemented M3E-4 baseline and the remaining
differences from a commercial Cortex-M3. An item is marked supported only when
RTL and directed or integrated verification exist.

## Core Execution

| Feature | Status |
|---|---|
| Thumb 16-bit decoding | Supported; exhaustive defined-output walk over all 65,536 halfwords |
| Thumb-2 base instruction decoding | Supported for the families listed below |
| R0-R12, LR, PC | Supported |
| Banked SP_main/SP_process | Supported |
| APSR N/Z/C/V/Q | Supported |
| Thread/Handler mode and privilege state | Supported; privilege checks cover special register writes |
| IT conditional execution | Supported and integration-tested |
| Little-endian code/data | Supported |
| Reset vector SP/PC fetch | Supported |
| Three-state logical pipeline | Fetch, decode/read, execute; multi-cycle memory/divide states |
| Exact commercial Cortex-M3 cycle timing | Not targeted |

## Instruction Families

| Family | Status |
|---|---|
| ADD/SUB/ADC/SBC/RSB/CMP/CMN | Supported |
| AND/ORR/EOR/BIC/ORN, MOV/MVN | Supported |
| Immediate and register shifts | Supported, including >=32 register counts |
| MUL, MLA, MLS | Supported |
| SMULL/UMULL/SMLAL/UMLAL | Supported with 64-bit writeback |
| UDIV/SDIV | Supported through iterative divider |
| Byte/halfword/word load/store | Supported |
| Signed and unprivileged load decoding | Decoder supported; privilege fault behavior partial |
| LDM/STM, PUSH/POP | Supported |
| LDRD/STRD | Supported with two ordered word transfers and optional base writeback |
| LDREX/STREX word | Supported with a local exclusive monitor |
| LDREXB/LDREXH/STREXB/STREXH | Decoder support is conservative; not integration-tested |
| SXTB/SXTH/UXTB/UXTH, REV family | Supported |
| BFC/BFI/SBFX/UBFX | Supported |
| CLZ, RBIT | Supported |
| SSAT/USAT | Supported |
| Branch, conditional branch, CBZ/CBNZ | Supported |
| BL, BLX, BX | Supported and integration-tested |
| MOVW/MOVT, ADR | Supported |
| MRS/MSR, CPS, barriers, hints | Supported baseline |
| TBB/TBH | Supported |
| SVC | Supported and integration-tested |
| BKPT/UDF | Routed to HardFault |

## Caches and Memory Protection

| Feature | Status |
|---|---|
| Instruction cache | Supported: two-way set-associative, 16 sets, 16-byte lines, 32 lines/512 bytes, true LRU; read-only and filled on cacheable miss |
| Data cache | Supported: two-way set-associative, 16 sets, 16-byte lines, 32 lines/512 bytes, true LRU; WB-WA and WT policies |
| Data write-back path | Supported: write hits update dirty lines, read/write misses allocate, and dirty LRU victims perform a complete line writeback before fill |
| Data write-through path | Supported: write hits issue a one-beat bus write before updating the cached line; WT misses bypass without allocation |
| Cache maintenance | Supported: addressed/all clean, invalidate, and clean-invalidate through held `maint_*` ports; clean preserves validity and clean-invalidate waits for successful writeback |
| Cache controls | Supported: `CCR.IC` and `CCR.DC`, both disabled at reset; default-map or MPU attributes gate allocation |
| Scalar unaligned accesses | Supported: unaligned byte, halfword, and word loads/stores use ordered bus transactions, with accesses crossing a word boundary split into two byte-strobed writes or read beats |
| Default memory map | Enforced when the MPU is disabled/background: top-bit `000` Code and `100` RAM are Normal WT cacheable; `001` SRAM and `011` RAM are Normal WB cacheable+bufferable; `010`/`110` Device, `101` Shared Device, and `111` System are non-cacheable; all Device/System ranges are instruction-XN |
| Write policy selection | Explicit cacheable+bufferable MPU attributes select WB-WA; non-bufferable cacheable regions use WT; APB accesses bypass allocation |
| Instruction/data-cache coherence | Supported for one CPU master: successful non-APB data writes clean dirty data first and then invalidate the matching I-cache line; unit and SoC tests cover WB and WT self-modifying code |
| Multi-master hardware coherence | Not implemented; there is no interconnect snoop, maintenance broadcast, or external cache-mailbox protocol |
| MPU | Supported subset: eight unified PMSAv7 regions, `MPU_TYPE/CTRL/RNR/RBAR/RASR`, RBAR/RASR aliases for regions 0-2, overlap priority, subregions, AP permissions, XN, `PRIVDEFENA`, and `HFNMIENA` |
| MPU attributes | Supported: cacheable, bufferable, shareable, and TEX outputs; default-map attributes remain visible with the MPU programmed off, and checks occur before cache/bus requests |
| Precise MemManage delivery | Supported: enabled MPU faults enter vector 4 with instruction-level return PC; data faults capture `MMFAR` and `MMARVALID`, instruction faults report `IACCVIOL`, and `SHCSR.MEMFAULTPENDED/MEMFAULTACT` track entry and exit |
| HardFault escalation | Supported: disabled or priority-blocked MemManage sets `HFSR.FORCED` and enters HardFault without normal MemManage active state |
| Fault precision for multi-beat data | Partial architectural precision: `MMFAR` identifies the rejected beat and the stacked PC restarts the instruction, but earlier allowed beats may already have reached memory |

## Debug and Trace

| Feature | Status |
|---|---|
| Halting debug | Supported through CoreDebug `DHCSR/DCRSR/DCRDR/DEMCR`; halt, resume, single-step, and architectural register read/write are integration-tested |
| DWT | Supported subset: four comparators, address masks, instruction-PC and data watch matches, comparator match status, cycle counter, and PC sample |
| FPB | Supported: four version-2 comparators, halfword-granular breakpoints, FP_CTRL key/control, and word-granular Code-to-SRAM remap |
| Core trace | Supported: four-entry compact event queue for retire, exception entry/exit, watchpoint, FPB, and DWT events, exposed on SoC `trace_*` pins and gated by `DEMCR.TRCENA` |
| Vector catch | Supported: HardFault, MemManage, and core reset-catch matching from `DEMCR`; halting requires `DHCSR.C_DEBUGEN` |
| Physical debug transport | Supported subset: SWD and JTAG SWJ-DP with DPIDR/ABORT/CTRL-STAT/SELECT/RDBUFF, one word-only MEM-AP with IDR/CSW/TAR/DRW, and an APB master routed to CoreDebug, DWT/FPB, and SCS |
| DebugMonitor exception delivery | Not implemented; `DEMCR.MON_EN` and monitor controls are exposed but do not create a Monitor exception |
| Integrated reset catch | Core logic is present, but `cortex_m3_soc` resets CoreDebug and the core together; integrated use needs retained debug controls across reset |
| Commercial ETM/ITM/TPIU | Not implemented; the trace interface is an educational event stream |

## Buses and SoC

| Feature | Status |
|---|---|
| Instruction/data AXI4 masters | Supported: independent read-only instruction and read/write data full AXI4 INCR masters |
| AXI burst subset | Supported: one to four 32-bit beats, `AxSIZE=2`, `AxBURST=INCR`, one-bit IDs fixed to zero, byte strobes, `WLAST`/`RLAST`, AW/W in either order, and non-OKAY response to burst error |
| Outstanding/interleaving | One outstanding transaction per AXI master; no multi-ID operation or write interleaving |
| AXI4-Lite | Legacy standalone bridge remains available but is not instantiated on either SoC cache path |
| APB peripherals | Supported through one APB burst adapter/master; the UART is internal at `0xE0041000-0xE0041FFF`, and other aperture addresses remain external |
| AXI peripherals | Supported: internal QSPI at `0x40000000-0x40000FFF` and GPIO at `0x40001000-0x40001FFF` use single-beat full AXI4 register accesses |
| UART | Supported: APB slave, independent 16-byte TX/RX FIFOs, 8N1 framing, integer system-clock baud divisor, error status, and interrupt output |
| QSPI/SPI | Supported: indirect FIFO transactions, SPI mode 0-3, standard 4-wire MOSI/MISO mode, integer clock divider, single/dual/quad command/address/data lanes, dummy cycles, and interrupt output |
| GPIO | Supported: 32 bidirectional pads, direction/output/input registers, atomic set/clear/toggle aliases, edge interrupt enables, and interrupt output |
| Debug APB | Supported: legacy `dbg_*` and SWJ-DP/MEM-AP share an arbitrated debug router; CoreDebug, DWT/FPB, and SCS are routed by normalized address, with DAP priority |

## Exceptions and System Control

| Feature | Status |
|---|---|
| Reset, NMI selection, HardFault, MemManage, SVC, 16 external IRQs | Supported subset |
| PendSV and SysTick pending/priority | Supported through SCS |
| Vector table and VTOR | Supported |
| 8-byte-aligned basic stacking frame | Supported |
| Exception return through BX with EXC_RETURN | Supported |
| EXC_RETURN validation | Supported for no-FP values F1/F9/FD |
| Priority selection, PRIMASK, FAULTMASK, BASEPRI | Supported |
| Nested exception priority selection | Supported by design; broader nesting regression remains |
| Tail-chaining optimization | Not optimized; pending work is serviced after return |
| Late-arrival optimization | Not implemented |
| Interruptible/continuable LDM/STM | Not implemented; instructions restart at an instruction boundary |
| Exception return through LDR to PC | Supported for F1/F9/FD EXC_RETURN |
| Exception return through POP to PC | Follow-on integration work |
| 16 external interrupt enable/pending/active/priority registers | Supported |
| Level-sensitive IRQ assertion | Supported |
| SysTick 24-bit timer | Supported |
| SCB CPUID, ICSR, VTOR, AIRCR, SCR, CCR, SHPR, SHCSR, CFSR/HFSR/MMFAR | Supported subset |
| Derived stacking/unstacking MemManage faults | Not implemented; `MSTKERR/MUNSTKERR` are not generated by frame accesses |

## Important Remaining Limits

- Multi-register and dual transfers use naturally aligned 32-bit bus words;
  unaligned splitting applies to scalar data accesses.
- Dual transfers use two ordered word transactions and restart the incomplete
  instruction after a fault; completed beats are not rolled back.
- The core uses an educational instruction-boundary controller rather than the
  exact r2p0 prefetch/store-buffer pipeline.
- Unsupported encodings raise HardFault instead of silently executing a
  different instruction.
- Multi-beat MPU faults suppress the rejected beat and remaining beats, but
  earlier completed beats remain visible. `MMFAR` names the rejected beat
  while the stacked PC restarts the incomplete instruction.
- Unprivileged PPB/SCS stores are blocked by entering HardFault, but a
  dedicated SCS access-fault status code is not reported.
- `FAULTMASK` is not a substitute for `HFNMIENA`, and architectural
  priority--1 unrecoverable lockup behavior is not modeled.
- AXI IDs beyond one bit, more than one outstanding transaction per master,
  write interleaving, and interconnect-level cache coherence are not
  implemented.
- The UART is fixed to 8N1 and has no parity, hardware flow control, or
  fractional baud divider.
- The QSPI controller provides FIFO-backed indirect transactions; it does not
  implement execute-in-place memory-mapped flash reads or external DMA.
- GPIO edge detection uses the raw pad input. Physical pad synchronizers,
  debounce filters, and glitch filters are board-integration responsibilities.
- The DAP implements DP bank zero, a word-only memory AP, AP `IDR`/`CFG`/`BASE`,
  and banked data registers `BD0`-`BD3`. It does not implement byte/halfword
  transfers, packed bursts, HABORT sideband, or physical two-/four-wire pin
  switching.
- The AP reaches CoreDebug, DWT/FPB, SCS/MPU, RAM, and internal AHB peripherals.
  An APB-to-AHB-Lite bridge arbitrates debug accesses with the CPU data master.
- DebugMonitor exception delivery, commercial ETM/ITM/TPIU, and full
  multi-counter DWT behavior remain absent.
- FPGA synthesis, timing closure, vendor I/O pads, and board download are
  outside this stage.
