        .syntax unified
        .thumb
        .cpu cortex-m3

        .section .text
        .word   0x00000800
        .word   reset_handler + 1

reset_handler:
        @ Enable the data cache. Peripheral regions must still bypass it.
        movw    r12, #0xED14
        movt    r12, #0xE000
        movs    r3, #3
        lsls    r3, r3, #16
        str     r3, [r12]

        @ GPIO: direction and output registers are at 0x40001000.
        movw    r0, #0x1000
        movt    r0, #0x4000
        movw    r1, #0xFFFF
        movt    r1, #0xFFFF
        str     r1, [r0, #0]
        movs    r1, #0xA5
        str     r1, [r0, #4]
        ldr     r9, [r0, #4]

        @ QSPI: write/read CLOCK_DIV at 0x40000008.
        movw    r1, #0x0000
        movt    r1, #0x4000
        movs    r3, #4
        str     r3, [r1, #8]
        ldr     r10, [r1, #8]

        @ UART: configure 4 clocks/bit, enable TX/RX, and transmit 0xA5.
        movw    r2, #0x1000
        movt    r2, #0xE004
        movs    r3, #4
        str     r3, [r2, #0xC]
        movs    r3, #7
        str     r3, [r2, #8]
        movs    r3, #0xA5
        str     r3, [r2, #0]

        @ Give the 8-clock-bit transmitter and synchronized receiver time to
        @ complete the loopback frame before reading RX DATA.
        movw    r4, #0x0400
uart_wait:
        subs    r4, r4, #1
        bne     uart_wait
        ldr     r11, [r2, #0]

        movs    r7, #0x5A
hold:
        b       hold

        .end
