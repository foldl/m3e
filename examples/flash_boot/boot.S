    .syntax unified
    .cpu cortex-m3
    .thumb

    .equ QSPI_BASE,             0x40000000
    .equ QSPI_CONTROL,          0x000
    .equ QSPI_STATUS,           0x004
    .equ QSPI_CLOCK_DIV,        0x008
    .equ QSPI_COMMAND,          0x00C
    .equ QSPI_ADDRESS,          0x010
    .equ QSPI_LENGTH,           0x014
    .equ QSPI_TX_DATA,          0x018
    .equ QSPI_RX_DATA,          0x01C
    .equ QSPI_IRQ_ENABLE,       0x020
    .equ QSPI_IRQ_STATUS,       0x024
    .equ QSPI_FLASH_CONTROL,    0x028
    .equ QSPI_FLASH_STATUS,     0x02C
    .equ QSPI_XIP_MODE,         0x040
    .equ BOOT_ICACHE_ENABLE_ADDR, 0x00000FF8
    .equ BOOT_XIP_MODE_ADDR,    0x00000FFC

    .equ QSPI_CONTROL_ENABLE,   0x00000001
    .equ QSPI_CONTROL_4WIRE,    0x01000001
    .equ QSPI_STATUS_CLEAR,     0x00000042
    .equ QSPI_STATUS_DONE,      0x00000002
    .equ QSPI_STATUS_ERROR,     0x00000040
    .equ QSPI_FLASH_BUSY,       0x00000001
    .equ QSPI_FLASH_ERROR,      0x00000002
    .equ QSPI_FLASH_WREN_ONLY,  0xA0000007

    @ Eight all-high clocks. In continuous EBh mode this is
    @ address=FFFFFF, mode=FF (M5-4=11), which exits to normal SPI.
    .equ QSPI_EXIT_CONTINUOUS,  0x002AFF0D
    .equ QSPI_READ_SR1,         0x00000513
    .equ QSPI_READ_SR2,         0x00003513
    .equ QSPI_WRITE_STATUS,     0x00000111

    .section .isr_vector, "a", %progbits
    .align 2
    .global __isr_vector
__isr_vector:
    .word 0x20008000
    .word Boot_Handler

    .section .text, "ax", %progbits
    .align 2
    .global Boot_Handler
    .type Boot_Handler, %function
    .thumb_func
Boot_Handler:
    @ XIP mode is loaded from the writable boot-RAM configuration word. The
    @ exit frame recovers any retained flash mode across a warm reset, and QE
    @ setup keeps the optional indirect 6Bh register path usable.
    bl w25q64_prepare_flash

    ldr r0, =0x00010000
    ldr sp, [r0]

    ldr r1, =0xE000ED08
    str r0, [r1]

    ldr r1, [r0, #4]

    @ Apply the boot-RAM instruction-cache policy. The default word is 1
    @ (enabled); DAP can replace 0x00000FF8 with 0 before reset to bypass it.
    ldr r2, =0xE000ED14
    ldr r3, [r2]
    ldr r0, =BOOT_ICACHE_ENABLE_ADDR
    ldr r0, [r0]
    tst r0, #1
    beq 1f
    orr r3, r3, #(1 << 17)
    b 2f
1:
    bic r3, r3, #(1 << 17)
2:
    str r3, [r2]
    dsb
    isb

    bx r1
    .size Boot_Handler, . - Boot_Handler

    @ Prepare the W25Q64 for normal SPI command decoding and optional
    @ indirect quad reads. XIP itself uses configured 03h/3Bh and does not
    @ require QE.
    @
    @ The indirect QSPI controller owns QSPI register accesses. The W25Q64
    @ management engine is used only for its WREN-only command primitive;
    @ QE policy, SR reads, the 01h/status write, polling, and verification all
    @ live here in boot RAM software.
    .type w25q64_prepare_flash, %function
    .thumb_func
w25q64_prepare_flash:
    push {r4, r5, r6, lr}
    ldr r4, =QSPI_BASE

    @ Default boot RAM word is 1 (3Bh dual). DAP can replace 0x00000FFC
    @ with 0 before a reset to select 03h single-lane XIP.
    ldr r0, =BOOT_XIP_MODE_ADDR
    ldr r0, [r0]
    and r0, r0, #1
    str r0, [r4, #QSPI_XIP_MODE]

    movs r0, #0
    str r0, [r4, #QSPI_CONTROL]
    str r0, [r4, #QSPI_IRQ_ENABLE]
    movs r0, #2
    str r0, [r4, #QSPI_CLOCK_DIV]
    movs r0, #3
    str r0, [r4, #QSPI_IRQ_STATUS]

    @ Exit-mode frame uses four lanes, so leave SPI_4WIRE clear.
    bl qspi_clear_status
    movs r0, #QSPI_CONTROL_ENABLE
    str r0, [r4, #QSPI_CONTROL]

    movs r0, #0xFF
    str r0, [r4, #QSPI_TX_DATA]
    str r0, [r4, #QSPI_TX_DATA]
    str r0, [r4, #QSPI_ADDRESS]
    movs r0, #2
    str r0, [r4, #QSPI_LENGTH]
    ldr r0, =QSPI_EXIT_CONTINUOUS
    str r0, [r4, #QSPI_COMMAND]
    bl qspi_wait_complete

    @ Standard single-lane SPI: IO0 is MOSI and IO1 is MISO.
    ldr r0, =QSPI_CONTROL_4WIRE
    str r0, [r4, #QSPI_CONTROL]

    bl qspi_read_sr2
    tst r0, #0x02
    bne 9f
    movs r6, r0                 @ preserve current SR2

    bl qspi_read_sr1
    movs r5, r0                 @ preserve current SR1

    ldr r0, =QSPI_FLASH_WREN_ONLY
    str r0, [r4, #QSPI_FLASH_CONTROL]
    movs r2, #64
1:
    subs r2, r2, #1
    bne 1b
2:
    ldr r1, [r4, #QSPI_FLASH_STATUS]
    tst r1, #QSPI_FLASH_ERROR
    bne 8f
    tst r1, #QSPI_FLASH_BUSY
    bne 2b

    @ Write SR1 and SR2 with 01h. Preserve SR1 and set only SR2.QE.
    bl qspi_clear_status
    str r5, [r4, #QSPI_TX_DATA]
    orr r0, r6, #0x02
    str r0, [r4, #QSPI_TX_DATA]
    movs r0, #2
    str r0, [r4, #QSPI_LENGTH]
    ldr r0, =QSPI_WRITE_STATUS
    str r0, [r4, #QSPI_COMMAND]
    bl qspi_wait_complete

    @ tW is 20 ms maximum. Poll SR1.BUSY until the status write completes.
3:
    bl qspi_read_sr1
    tst r0, #0x01
    bne 3b

    bl qspi_read_sr2
    tst r0, #0x02
    beq 8f
9:
    pop {r4, r5, r6, pc}
8:
    b 8b
    .size w25q64_prepare_flash, . - w25q64_prepare_flash

    .type qspi_clear_status, %function
    .thumb_func
qspi_clear_status:
    movs r0, #QSPI_STATUS_CLEAR
    str r0, [r4, #QSPI_STATUS]
    bx lr

    .type qspi_wait_complete, %function
    .thumb_func
qspi_wait_complete:
    ldr r1, [r4, #QSPI_STATUS]
    tst r1, #QSPI_STATUS_ERROR
    bne qspi_boot_fail
    tst r1, #QSPI_STATUS_DONE
    beq qspi_wait_complete
    bx lr

    .type qspi_read_sr1, %function
    .thumb_func
qspi_read_sr1:
    push {lr}
    bl qspi_clear_status
    movs r0, #1
    str r0, [r4, #QSPI_LENGTH]
    ldr r0, =QSPI_READ_SR1
    str r0, [r4, #QSPI_COMMAND]
    bl qspi_wait_complete
    ldr r0, [r4, #QSPI_RX_DATA]
    pop {pc}

    .type qspi_read_sr2, %function
    .thumb_func
qspi_read_sr2:
    push {lr}
    bl qspi_clear_status
    movs r0, #1
    str r0, [r4, #QSPI_LENGTH]
    ldr r0, =QSPI_READ_SR2
    str r0, [r4, #QSPI_COMMAND]
    bl qspi_wait_complete
    ldr r0, [r4, #QSPI_RX_DATA]
    pop {pc}

    .type qspi_boot_fail, %function
    .thumb_func
qspi_boot_fail:
    b qspi_boot_fail
    .size qspi_boot_fail, . - qspi_boot_fail

    .ltorg
