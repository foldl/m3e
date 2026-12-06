        .syntax unified
        .thumb
        .cpu cortex-m3

        .section .text
        .word   0x00000800
        .word   reset_handler + 1

reset_handler:
        @ Enable CCR.DC and CCR.IC.
        movw    r0, #0xED14
        movt    r0, #0xE000
        movs    r1, #3
        lsls    r1, r1, #16
        str     r1, [r0]

        @ First access fills the data cache; second access should hit.
        movs    r2, #0x40
        ldr     r3, [r2]
        ldr     r3, [r2]
        adds    r3, #1
        str     r3, [r2]
        ldr     r4, [r2]

        @ Exercise the external APB master.
        movw    r5, #0x0000
        movt    r5, #0xE004
        movs    r6, #0xA5
        str     r6, [r5]
        ldr     r6, [r5]

        movs    r7, #0x55
        b       .

        .org    0x40
        .word   0x12345678

        .end

