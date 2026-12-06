# M3E-2 Compatibility Matrix

This matrix records the implemented baseline and the remaining differences from
a commercial Cortex-M3. An item is marked supported only when RTL and a
directed test exist.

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
| LDRD/STRD | Supported with two sequential word transfers and optional base writeback |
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

## M3E-2 Subsystems

| Feature | Status |
|---|---|
| Instruction cache | Supported: direct-mapped, 16 lines x 4 words (256 bytes, 16-byte lines), read-only, line fill on cacheable miss, bypass on non-cacheable/disabled accesses |
| Data cache | Supported: direct-mapped 256-byte cache, write-through, partial-byte update, read allocation, no write allocation, bypass on non-cacheable/device accesses |
| Cache controls | Supported: `CCR.IC` and `CCR.DC`, both disabled at reset; MPU/default-map cacheable attributes gate allocation |
| Instruction/data-cache coherence | Supported in the SoC for CPU data writes: each successful data write invalidates the corresponding instruction-cache line; integration-tested with shared AXI memory |
| MPU | Supported subset: eight unified PMSAv7 regions, `MPU_TYPE/CTRL/RNR/RBAR/RASR`, RBAR/RASR aliases for regions 0-2, region priority, subregions, AP permissions, XN, `PRIVDEFENA`, and `HFNMIENA` |
| MPU attributes | Supported: cacheable, bufferable, shareable, and TEX outputs; instruction and data checks occur before cache/bus requests |
| MPU fault reporting | Supported as HardFault escalation: instruction and data violations set CFSR `IACCVIOL`/`DACCVIOL` and HFSR `FORCED`; rejected data traffic is checked not to reach AXI or APB |
| MemManage exception delivery and precise MemManage state | Deferred; MPU violations currently use the HardFault path |
| Halting debug | Supported through CoreDebug `DHCSR/DCRSR/DCRDR/DEMCR` over the SoC debug APB port; halt, resume, single-step, and register read/write are integration-tested |
| Debug monitor, vector catch, FPB breakpoints, DWT watchpoints | Deferred; DEMCR fields are storage-only where exposed |
| AXI4-Lite memory | Supported with independent instruction/data masters, one outstanding transaction per master, AW/W independent handshakes, 32-bit data, byte strobes, and non-OKAY response mapping to `error` |
| APB peripherals | Supported through one APB master, with wait states and `PSLVERR` mapped to `error`; the SoC routes `0xE0040000-0xE00FFFFF` to APB |
| AXI bursts, multiple IDs/outstanding transactions, write interleaving | Deferred |

## Exceptions and System Control

| Feature | Status |
|---|---|
| Reset, SVC, HardFault, 16 external IRQs | Supported |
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
| Fault address/status precision | Partial; CFSR/HFSR hooks and HardFault entry exist |
| 16 external interrupt enable/pending/active/priority registers | Supported |
| Level-sensitive IRQ assertion | Supported |
| SysTick 24-bit timer | Supported |
| SCB CPUID, ICSR, VTOR, AIRCR, SCR, CCR, SHPR, SHCSR, fault status | Supported subset |

## Deliberately Deferred

| Feature | Decision |
|---|---|
| Floating-point extension | Unsupported |
| DSP parallel arithmetic | Unsupported |
| Coprocessors | Unsupported except for control-register/personality accesses where applicable |
| Branch prediction | Not implemented |
| Associative caches, write-back dirty eviction, cache maintenance broadcasts | Deferred |
| Full MemManage exception delivery | Deferred; MPU violations currently escalate as HardFault |
| FPB breakpoints, DWT watchpoints, ETM, ITM, TPIU, SW/JTAG-DP | Deferred |
| FPGA synthesis, timing closure, board download | Explicitly out of this stage |

## Important Behavioral Limits

- Memory handshake traffic uses aligned 32-bit word addresses with byte-lane
  strobes. Byte and halfword data accesses are extracted from the containing
  word.
- Unaligned word accesses are not split across bus transactions.
- Dual transfers are performed as two ordered word transactions and are
  restarted rather than continued after an injected bus fault.
- The core uses an educational instruction-boundary controller rather than the
  exact r2p0 prefetch/store-buffer pipeline.
- Unsupported encodings raise HardFault instead of silently executing a
  different instruction.
- The SoC caches are direct-mapped, non-write-allocate, and have no external
  coherence protocol or multi-master cache-maintenance broadcast.
- A later multi-beat or dual-beat MPU violation suppresses the rejected beat
  and remaining beats, but earlier completed beats may remain visible and the
  stacked return PC identifies the incomplete instruction. Precise MemManage
  reporting for multi-cycle instructions is deferred.
- Unprivileged PPB/SCS stores are blocked by entering HardFault, but a
  dedicated SCS access-fault status code is not yet reported.
- CoreDebug is reachable through the debug APB port; a physical SWD/JTAG Debug
  Access Port transport is not implemented.

