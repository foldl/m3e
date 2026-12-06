        .syntax unified
        .thumb
        .cpu cortex-m3

        .section .text
        .word   0x00002000
        .word   reset_handler + 1

        .org    0x0C
        .word   hardfault_handler + 1

        .org    0x10
        .word   memmanage_handler + 1

        .org    0x40
reset_handler:
        @ Region 0 denies and marks 0x400-0x7FF execute-never.
        movw    r0, #0xED98
        movt    r0, #0xE000
        movs    r1, #0
        str     r1, [r0]
        movw    r0, #0xED9C
        movt    r0, #0xE000
        movw    r1, #0x0400
        str     r1, [r0]
        movw    r0, #0xEDA0
        movt    r0, #0xE000
        movw    r1, #0x0013
        movt    r1, #0x1000
        str     r1, [r0]

        movw    r0, #0xED24
        movt    r0, #0xE000
        movw    r1, #0
        movt    r1, #1
        str     r1, [r0]

        movw    r0, #0xED94
        movt    r0, #0xE000
        movs    r1, #5
        str     r1, [r0]

        movw    r2, #0x0401
        bx      r2
        movs    r7, #0xEE
        b       .

        .org    0x100
hardfault_handler:
        movs    r7, #0xD3
        b       .

        .org    0x120
memmanage_handler:
        @ The stacked PC is the instruction at the execute-never address.
        ldr     r3, [sp, #24]
        movw    r4, #0x0400
        cmp     r3, r4
        bne     bad_memmanage

        @ IACCVIOL is set and MMARVALID is clear.
        movw    r0, #0xED28
        movt    r0, #0xE000
        ldr     r1, [r0]
        movs    r6, #0x81
        ands    r6, r1
        cmp     r6, #0x01
        bne     bad_memmanage

        movw    r0, #0xED2C
        movt    r0, #0xE000
        ldr     r5, [r0]
        cmp     r5, #0
        bne     bad_memmanage

        movs    r7, #0x55
        b       .

bad_memmanage:
        movs    r7, #0xEE
        b       .

        .org    0x400
forbidden_code:
        movs    r7, #0xEE
        b       .

        .end
