        .syntax unified
        .thumb
        .cpu cortex-m3

        .section .text
        .word   0x00000800
        .word   reset_handler + 1

reset_handler:
        movs    r0, #0x40
        ldrd    r2, r3, [r0]
        movs    r1, #0x50
        strd    r2, r3, [r1]
        ldr     r4, [r1, #0]
        ldr     r5, [r1, #4]
        movs    r6, #0x55
        b       .

        .org    0x40
        .word   0x11223344
        .word   0x55667788

        .end

