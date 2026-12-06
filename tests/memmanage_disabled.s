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
        @ Region 0 denies the scalar load below.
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

        @ SHCSR.MEMFAULTENA remains clear.
        movw    r0, #0xED24
        movt    r0, #0xE000
        movs    r1, #0
        str     r1, [r0]

        movw    r0, #0xED94
        movt    r0, #0xE000
        movs    r1, #5
        str     r1, [r0]

        movw    r2, #0x1000
fault_load:
        ldr     r3, [r2]
        movs    r7, #0xEE
        b       .

        .org    0x100
hardfault_handler:
        ldr     r3, [sp, #24]
        movw    r4, #0x0082
        cmp     r3, r4
        bne     bad_hardfault

        movw    r0, #0xED28
        movt    r0, #0xE000
        ldr     r1, [r0]
        movs    r6, #0x82
        ands    r6, r1
        cmp     r6, #0x82
        bne     bad_hardfault

        movw    r0, #0xED34
        movt    r0, #0xE000
        ldr     r2, [r0]
        movw    r6, #0x1000
        cmp     r2, r6
        bne     bad_hardfault

        @ HFSR.FORCED records disabled-MemManage escalation.
        movw    r0, #0xED2C
        movt    r0, #0xE000
        ldr     r5, [r0]
        lsrs    r5, r5, #30
        cmp     r5, #1
        bne     bad_hardfault

        movs    r7, #0x55
        b       .

bad_hardfault:
        movs    r7, #0xEE
        b       .

        .org    0x180
memmanage_handler:
        movs    r7, #0xD4
        b       .

        .org    0x1000
        .word   0x24681357

        .end
