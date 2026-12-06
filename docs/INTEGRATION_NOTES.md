# M3E-2 Integration Notes

## Integration Levels

`cortex_m3_core` is the reusable processor with its original ready/error
instruction and data ports, internal SCS/PPB, MPU checking, and debug hooks.
`cortex_m3_soc` is the current M3E-2 integration: it adds caches, independent
instruction/data AXI4-Lite masters, an external APB master, and a separate
CoreDebug APB slave.

The core still treats memory as variable latency. Requests hold address,
write data, and strobes stable until completion. The SoC adapters preserve that
contract while translating to AXI4-Lite or APB.

## Execution and Boot

The core is an instruction-boundary engine with logical Fetch,
Decode/Register Read, and Execute stages. Scalar instructions retire in one
execution cycle. Memory, divide, long multiply, and multiple/dual transfers use
explicit completion states while the front end holds the current instruction.

After reset:

1. Read vector-table word `0x00000000` into SP_main.
2. Read vector-table word `0x00000004`.
3. Drop bit zero, enter at the resulting Thumb address, and set EPSR.T from
   the vector's bit zero.

Caches are disabled at reset. Software enables them with `CCR.IC` (bit 17) and
`CCR.DC` (bit 16).

## SoC Address Routing

The core handles internal PPB accesses in `0xE000E000-0xE000EFFF`, including
the SCS and MPU registers, without an external data transaction.

External data accesses are routed as follows:

| Address range | Destination |
|---|---|
| `0xE0040000-0xE00FFFFF` | External APB master |
| Other data addresses | Data AXI4-Lite master, after data-cache handling |
| Instruction addresses | Instruction cache, then instruction AXI4-Lite master |

The debug APB slave is independent of the external peripheral APB master. Its
register selection uses `PADDR[11:0]`, so a debug transport may place the
CoreDebug registers at the architectural base and access offsets `0x0F0`-
`0x0FC`.

## Caches and Coherence

Both caches are direct-mapped with 16 lines of four 32-bit words. Instruction
cache misses fill cacheable lines; non-cacheable/disabled accesses bypass it.
The data cache is write-through, updates matching lines after successful
writes, does not allocate on writes, and bypasses cacheable storage for APB
device addresses.

Each successful CPU data write invalidates the instruction-cache line selected
by that data address. The shared-memory SoC bench verifies the resulting
single-master self-modifying-code path: the write reaches data AXI memory, the
data cache observes the new value, and a later instruction fetch sees the
patched instruction.

There is no external multi-master coherence protocol, cache-maintenance
broadcast, associative replacement, write allocation, or dirty-line eviction.

## MPU and Fault Behavior

The MPU checks instruction fetch and each scalar, multiple-transfer, and
dual-transfer data beat before it reaches the caches or external buses. The
address and read/write direction are selected for the actual pending beat, so
LDM/STM and both LDRD/STRD halves are checked independently. It supports eight
regions, overlap priority, subregions, AP permissions, XN, `PRIVDEFENA`,
`HFNMIENA`, and RBAR/RASR aliases for regions 0-2. `FAULTMASK` is not treated
as the `HFNMIENA` high-priority-handler condition.

Condition-failed load/store instructions are not sent to the MPU or bus.
Unprivileged stores to the internal PPB/SCS write path are blocked and routed
to HardFault, preventing MPU, NVIC, and SCB modification. An MPU violation
prevents the rejected transaction from being issued to AXI or APB. It sets CFSR
`IACCVIOL` or `DACCVIOL`, sets HFSR `FORCED`, and enters HardFault. MemManage
exception delivery and precise MemManage state are deferred.

The integrated data-fault test verifies the handler marker, CFSR bit, IPSR, and
absence of lockup. `tb_root_mpu_precision` verifies cross-region multi-transfer
and second-beat dual-transfer rejection with no forbidden request, false/true
IT conditions, `FAULTMASK` classification, and unprivileged PPB write
rejection. The standalone instruction-fault bench verifies the XN path and
`IACCVIOL`. `tb_m3_soc_mpu_fault` additionally checks that rejected SoC traffic
produces no AXI or APB request.

Precision is partial for faults after earlier transfer beats: completed beats
remain visible and the rejected beat is suppressed, while the stacked return
PC identifies the incomplete instruction. Current MPU and SCS-store faults use
HardFault rather than precise MemManage reporting, and no dedicated SCS
access-fault status is recorded for the unprivileged PPB write case.

## Debug

`m3_debug_unit` implements halt/resume/step control and CoreDebug register
access. `DHCSR` writes require key `0xA05F`; register transfers through
`DCRSR`/`DCRDR` are accepted only while halted. A halt during a multi-cycle
operation remains pending until the core reaches an instruction boundary.

Supported register selectors include R0-R12, current SP, LR, PC, xPSR, MSP,
PSP, and packed CONTROL/FAULTMASK/BASEPRI/PRIMASK. FPB/DWT, vector catch,
DebugMonitor delivery, and a physical SWD/JTAG DAP are not implemented.

## Verification

`make test` covers the M3E-1 programs, debug/MPU programs, cached AXI/APB SoC
program, shared-memory cache-coherence program, instruction-side MPU fault,
and SoC MPU rejection/no-bus-traffic program. `make lint` elaborates the core
and SoC explicitly.
