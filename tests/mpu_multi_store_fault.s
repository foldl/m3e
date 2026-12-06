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

        @ Base 0x1024 is denied, but STMDB starts at 0x1018. The first two
        @ stores are allowed; the third crosses into region 1.
        movw    r0, #0x1024
        movw    r1, #0x7788
        movt    r1, #0x5566
        movw    r2, #0xBBCC
        movt    r2, #0x99AA
        movw    r3, #0xFF00
        movt    r3, #0xDDEE
        adr     r4, faulting_store
faulting_store:
        stmdb   r0!, {r1, r2, r3}
        movs    r7, #0x66
        b       .

        .org    0x100
hardfault_handler:
        @ The stacked PC must identify the incomplete STMDB so software can
        @ resume the faulting instruction after changing MPU permissions.
        ldr     r3, [sp, #24]
        cmp     r3, r4
        bne     bad_return_pc
        movs    r7, #0x55
        b       .

bad_return_pc:
        movs    r7, #0xEE
        b       .

        .org    0x1018
        .word   0xAAAAAAAA
        .word   0xBBBBBBBB
        .word   0x33333333

        .end
