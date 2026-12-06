# PMSAv7 MPU

`rtl/memory/m3_mpu.v` implements eight unified ARMv7-M protection regions.
Its register offsets are relative to `0xE000ED90`:

| Offset | Register |
|---|---|
| `0x00` | MPU_TYPE |
| `0x04` | MPU_CTRL |
| `0x08` | MPU_RNR |
| `0x0C` | MPU_RBAR |
| `0x10` | MPU_RASR |
| `0x14`/`0x18` | Alias 1 RBAR/RASR |
| `0x1C`/`0x20` | Alias 2 RBAR/RASR |
| `0x24`/`0x28` | Alias 3 RBAR/RASR |

The checker is combinational and returns instruction/data permission,
execute-never, cacheable, bufferable, shareable, and TEX information. When
regions overlap, the highest-numbered matching enabled region wins. Region
sub-region disable bits are honored for regions of 256 bytes and larger.

Access permissions implement the PMSAv7 AP encodings for privileged and
unprivileged accesses. `PRIVDEFENA` supplies privileged background access.
`HFNMIENA` controls MPU behavior for NMI/HardFault priority execution.
`FAULTMASK` does not select that high-priority MPU behavior; it is not an alias
for `HFNMIENA`.

The standalone test is `sim/memory/tb_m3_mpu.v`. It covers register and alias
access, overlap priority, sub-region disable, XN, read/write permissions,
privilege, disabled-MPU background behavior, and memory attributes.

The integrated core checks instruction and data accesses before they reach a
cache or external bus. Data permission is re-evaluated for every scalar,
multiple-transfer, and dual-transfer beat using that beat's address and write
direction. A rejected beat is not issued. A violation sets CFSR `IACCVIOL` or
`DACCVIOL` and HFSR `FORCED`, then enters HardFault. Condition-failed
load/store instructions do not request data and therefore do not raise a data
MPU fault. Unprivileged stores to the internal PPB/SCS are blocked and routed
to HardFault so they cannot change the MPU, NVIC, or SCB.

`sim/tb_root_mpu.v` verifies a scalar data-side fault;
`sim/tb_root_mpu_instr.v` verifies an instruction-side XN fault;
`sim/tb_root_mpu_precision.v` verifies cross-region LDM/STM and second-beat
LDRD/STRD rejection, conditional execution, `FAULTMASK` classification, and
unprivileged PPB write rejection; `sim/tb_m3_soc_mpu_fault.v` verifies that
rejected SoC traffic does not appear on AXI or APB. All four benches are
selected by `make test`.

Limits:

- MPU region sizes below 32 bytes are not supported.
- Subregion disable is applied only for regions of 256 bytes or larger.
- RBAR/RASR aliases are provided only for regions 0, 1, and 2.
- MemManage exception delivery, MMFAR precision for all fault classes, and
  full fault classification remain deferred; current MPU faults use HardFault.
- Multiple and dual transfers can have already completed earlier beats when a
  later beat faults. Those earlier accesses are visible, while the rejected
  beat is not issued. Exception entry stacks the address of the incomplete
  instruction so a handler can change permissions and retry it.
- Unprivileged PPB/SCS store rejection uses HardFault. The current status path
  does not report a dedicated SCS access-fault cause.

