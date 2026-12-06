        .syntax unified
        .thumb
        .cpu cortex-m3

        .section .text
        .word   0x00000800
        .word   reset_handler + 1

reset_handler:
        @ Enable external interrupt 0 in NVIC_ISER0.
        movw    r3, #0xE100
        movt    r3, #0xE000
        movs    r4, #1
        str     r4, [r3, #0]

        @ Give interrupt 0 highest configurable priority.
        movw    r3, #0xE400
        movt    r3, #0xE000
        movs    r4, #0
        str     r4, [r3, #0]

        movs    r6, #0x11
wait_loop:
        wfi
        b       wait_loop

        .org    0x40
        .word   irq0_handler + 1

irq0_handler:
        movs    r7, #0x55
        bx      lr

        .end

