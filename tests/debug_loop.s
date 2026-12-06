        .syntax unified
        .thumb
        .cpu cortex-m3

        .section .text
        .word   0x00000800
        .word   reset_handler + 1

reset_handler:
        movs    r0, #0
counter_loop:
        adds    r0, #1
        b       counter_loop

        .end

