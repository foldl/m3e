        .syntax unified
        .thumb
        .cpu cortex-m3

        .section .text
        .word   0x00000800          @ initial SP
        .word   reset_handler + 1   @ reset vector, Thumb bit set

reset_handler:
        movs    r0, #5
        movs    r1, #7
        adds    r2, r0, r1          @ r2 = 12
        subs    r3, r2, #3          @ r3 = 9
        lsls    r4, r3, #2          @ r4 = 36

        movs    r5, #0x40
        str     r4, [r5, #0]
        ldr     r6, [r5, #0]
        adds    r6, #4              @ r6 = 40

        movs    r0, #0x11
        movs    r1, #0x22
        push    {r0, r1}
        movs    r0, #0
        movs    r1, #0
        pop     {r0, r1}
        cmp     r0, #0x11
        bne     fail_handler
        cmp     r1, #0x22
        bne     fail_handler

        bl      leaf_function
        cmp     r6, #40
        bne     fail_handler
        movs    r7, #0x55
        b       .

leaf_function:
        movs    r7, #0x2a
        bx      lr

fail_handler:
        movs    r7, #0xee
        b       .

        .end

