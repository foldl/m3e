# Top-Level Integration Notes

## Execution Model

`rtl/cortex_m3_core.v` is an instruction-boundary engine with logical Fetch,
Decode/Register Read, and Execute stages. Scalar instructions retire in one
execution cycle. Memory, divide, long multiply, and multiple-register transfers
use explicit completion states while the front end holds the current instruction.

The fetch unit requests a halfword at a time from an aligned-word instruction
port. It joins a second halfword for Thumb-2 and advances exactly one
instruction length after acceptance.

## Boot

After reset:

1. Read vector-table word `0x00000000` and write it to SP_main.
2. Read vector-table word `0x00000004`.
3. Drop bit zero, branch to the resulting Thumb address, and set EPSR.T from
   the vector's bit zero.
4. Redirect the fetch unit and begin normal instruction execution.

## Data Accesses

The bus controller presents one aligned 32-bit word address. Byte lanes are
selected with `data_wstrb`, and write data is shifted into the selected lanes.
Loads return the aligned containing word and the core extracts bytes or
halfwords according to the original access address.

PPB addresses in `0xE0000000-0xE000FFFF` are serviced internally by `m3_scs`
without an external data transaction.

## Exceptions

The core selects an eligible pending exception at an instruction boundary
using exception number, priority, PRIMASK, FAULTMASK, and BASEPRI state.
It then:

1. Subtracts and 8-byte aligns the active SP.
2. Stores R0-R3, R12, LR, ReturnAddress, and stacked xPSR.
3. Reads the vector from `VTOR + 4 * exception_number`.
4. Writes EXC_RETURN to LR, enters Handler mode on SP_main, and redirects fetch.

`BX LR` or a load to PC with an F1/F9/FD EXC_RETURN starts the reverse
sequence. The core validates the value, deactivates the exception, reads the
basic frame, restores the selected SP bank and xPSR, and redirects to the
stacked return address.

## Integration-Tested Programs

- scalar arithmetic, shifts, and UMULL high/low writeback;
- byte/halfword subword and register-offset memory;
- Thumb-2 indexed load/store and negative writeback;
- LDRD/STRD dual-word transfers;
- BL/BX plus PUSH/POP;
- IT/EQ and IT/NE;
- SVC, external IRQ0, SysTick, and HardFault;
- exception return through both BX and LDR-to-PC;
- LDREX/STREX success and failure.

