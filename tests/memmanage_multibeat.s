        .syntax unified
        .thumb
        .cpu cortex-m3

        .section .text
        .word   0x00000800
        .word   reset_handler + 1

        .org    0x0C
        .word   hardfault_handler + 1

        .org    0x10
        .word   memmanage_handler + 1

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

        @ Region 1 denies the final 32 bytes.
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

        movw    r0, #0xED24
        movt    r0, #0xE000
        movw    r1, #0
        movt    r1, #1
        str     r1, [r0]

        movw    r0, #0xED94
        movt    r0, #0xE000
        movs    r1, #5
        str     r1, [r0]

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
        movs    r7, #0xEE
        b       .

        .org    0x100
hardfault_handler:
        movs    r7, #0xD3
        b       .

        .org    0x120
memmanage_handler:
        @ The exception returns to the start of the interrupted STMDB.
        ldr     r3, [sp, #24]
        movw    r4, #0x00D0
        cmp     r3, r4
        bne     bad_memmanage

        @ MMFAR identifies the rejected third beat, not the instruction start.
        movw    r0, #0xED34
        movt    r0, #0xE000
        ldr     r2, [r0]
        movw    r6, #0x1020
        cmp     r2, r6
        bne     bad_memmanage

        movw    r0, #0xED28
        movt    r0, #0xE000
        ldr     r1, [r0]
        movs    r6, #0x82
        ands    r6, r1
        cmp     r6, #0x82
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

        .org    0x1018
        .word   0xAAAAAAAA
        .word   0xBBBBBBBB
        .word   0x33333333

        .end
