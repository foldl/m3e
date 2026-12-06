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

        @ MPU_RBAR = 0x400 (1 KiB aligned)
        movw    r0, #0xED9C
        movt    r0, #0xE000
        movw    r1, #0x00000400
        str     r1, [r0]

        @ MPU_RASR: 1 KiB, no access, execute never, enabled.
        movw    r0, #0xEDA0
        movt    r0, #0xE000
        movw    r1, #0x0013
        movt    r1, #0x1000
        str     r1, [r0]

        @ MPU_CTRL = ENABLE | PRIVDEFENA
        movw    r0, #0xED94
        movt    r0, #0xE000
        movs    r1, #5
        str     r1, [r0]

        @ Fetch from the execute-never region.
        movw    r2, #0x0401
        bx      r2

        movs    r7, #0xEE
        b       .

        .org    0x100
hardfault_handler:
        @ Read CFSR. Bit [0] is IACCVIOL.
        movw    r0, #0xED28
        movt    r0, #0xE000
        ldr     r1, [r0]
        movs    r7, #0x55
        b       .

        .org    0x400
forbidden_code:
        movs    r7, #0xEE
        b       .

        .end
