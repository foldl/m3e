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
        @ Region 0 gives unprivileged code read/write/execute access to 0-1 KiB.
        movw    r0, #0xED98
        movt    r0, #0xE000
        movs    r1, #0
        str     r1, [r0]
        movw    r0, #0xED9C
        movt    r0, #0xE000
        movs    r1, #0
        str     r1, [r0]
        movw    r0, #0xEDA0
        movt    r0, #0xE000
        movw    r1, #0x0013
        movt    r1, #0x0300
        str     r1, [r0]

        movw    r0, #0xED94
        movt    r0, #0xE000
        movs    r1, #5
        str     r1, [r0]

        @ Switch to unprivileged mode, then attempt to clear MPU_CTRL.
        movs    r0, #1
        msr     control, r0
        movw    r0, #0xED94
        movt    r0, #0xE000
        movs    r1, #0
        str     r1, [r0]
        movs    r6, #0x66
        b       .

        .org    0x100
hardfault_handler:
        movw    r0, #0xED28
        movt    r0, #0xE000
        ldr     r1, [r0]
        movs    r7, #0x55
        b       .

        .end
