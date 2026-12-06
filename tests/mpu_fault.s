        .syntax unified
        .thumb
        .cpu cortex-m3

        .section .text
        .word   0x00000800
        .word   reset_handler + 1

        .org    0x0C
        .word   hardfault_handler + 1

        .org    0x40
reset_handler:
        @ MPU_RNR = 0
        movw    r0, #0xED98
        movt    r0, #0xE000
        movs    r1, #0
        str     r1, [r0]

        @ MPU_RBAR = 0x1000
        movw    r0, #0xED9C
        movt    r0, #0xE000
        movw    r1, #0x1000
        str     r1, [r0]

        @ MPU_RASR: 1 KiB, no access, enabled.
        movw    r0, #0xEDA0
        movt    r0, #0xE000
        movs    r1, #0x13
        str     r1, [r0]

        @ MPU_CTRL = ENABLE | PRIVDEFENA
        movw    r0, #0xED94
        movt    r0, #0xE000
        movs    r1, #5
        str     r1, [r0]

        @ This load must raise a data-access violation.
        movw    r2, #0x1000
        ldr     r3, [r2]
        movs    r7, #0xEE
        b       .

        .org    0x100
hardfault_handler:
        @ Read CFSR. Bit [1] is DACCVIOL.
        movw    r0, #0xED28
        movt    r0, #0xE000
        ldr     r1, [r0]
        movs    r7, #0x55
        b       .

        .end

