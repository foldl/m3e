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

        @ Enable the MPU with privileged default-map access.
        movw    r0, #0xED94
        movt    r0, #0xE000
        movs    r1, #5
        str     r1, [r0]

        @ Base 0x1024 is denied, but LDMDB starts at 0x1018. The first two
        @ words are allowed; the third crosses into region 1.
        movw    r0, #0x1024
        movs    r8, #0
        movs    r9, #0
        movs    r10, #0
        ldmdb   r0!, {r8, r9, r10}
        movs    r7, #0x66
        b       .

        .org    0x100
hardfault_handler:
        movw    r0, #0xED28
        movt    r0, #0xE000
        ldr     r1, [r0]
        movs    r7, #0x55
        b       .

        .org    0x1018
        .word   0x11111111
        .word   0x22222222
        .word   0x33333333

        .end
