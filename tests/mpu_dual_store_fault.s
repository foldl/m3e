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
        @ Region 0 permits 0x1000-0x103F.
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
        movw    r1, #0x000B
        movt    r1, #0x0300
        str     r1, [r0]

        @ Higher-priority region 1 denies 0x1020-0x103F.
        movw    r0, #0xED98
        movt    r0, #0xE000
        movs    r1, #1
        str     r1, [r0]
        movw    r0, #0xED9C
        movt    r0, #0xE000
        movw    r1, #0x1020
        str     r1, [r0]
        movw    r0, #0xEDA0
        movt    r0, #0xE000
        movs    r1, #0x09
        str     r1, [r0]

        movw    r0, #0xED94
        movt    r0, #0xE000
        movs    r1, #5
        str     r1, [r0]

        @ The first STRD word is allowed; its second word is denied.
        movw    r0, #0x101C
        movw    r1, #0xBABE
        movt    r1, #0xCAFE
        movw    r2, #0xBEEF
        movt    r2, #0xDEAD
        strd    r1, r2, [r0]
        movs    r7, #0x66
        b       .

        .org    0x100
hardfault_handler:
        movw    r0, #0xED28
        movt    r0, #0xE000
        ldr     r1, [r0]
        movs    r7, #0x55
        b       .

        .org    0x101C
        .word   0x44444444
        .org    0x1020
        .word   0x55555555

        .end
