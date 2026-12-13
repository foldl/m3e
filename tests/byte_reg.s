        .syntax unified
        .thumb
        .cpu cortex-m3

        .section .text
        .word   0x20000800
        .word   reset_handler + 1

reset_handler:
        movs    r0, #0x40
        movs    r1, #0
        movs    r2, #0x11
        strb    r2, [r0, r1]
        adds    r1, #1
        movs    r2, #0x22
        strb    r2, [r0, r1]
        adds    r1, #1
        movs    r2, #0x33
        strb    r2, [r0, r1]
        movs    r7, #0x55
        b       .

        .end
