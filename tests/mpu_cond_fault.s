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
        @ Region 0 denies the 32-byte range 0x1000-0x101F.
        movw    r0, #0xED98
        movt    r0, #0xE000
        movs    r1, #0
        str     r1, [r0]
        movw    r0, #0xED9C
        movt    r0, #0xE000
        movw    r1, #0x1000
        str     r1, [r0]
        movw    r0, #0xEDA0
        movt    r0, #0xE000
        movs    r1, #0x09
        str     r1, [r0]

        movw    r0, #0xED94
        movt    r0, #0xE000
        movs    r1, #5
        str     r1, [r0]

        @ EQ is false here, so this denied load must be skipped.
        movw    r2, #0x1000
        movs    r4, #7
        movs    r5, #8
        cmp     r4, r5
        it      eq
        ldreq   r3, [r2]
        movs    r6, #0x31

        @ EQ is true here, so the same denied load must fault.
        movs    r4, #8
        cmp     r4, r4
        it      eq
        ldreq   r3, [r2]
        movs    r7, #0x66
        b       .

        .org    0x100
hardfault_handler:
        movw    r0, #0xED28
        movt    r0, #0xE000
        ldr     r1, [r0]
        movs    r7, #0x55
        b       .

        .org    0x1000
        .word   0x13572468

        .end
