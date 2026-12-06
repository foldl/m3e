        .syntax unified
        .thumb
        .cpu cortex-m3

        .section .text
        .word   0x00000800
        .word   reset_handler + 1

        .org    0x40
reset_handler:
        @ Enable CCR.DC and CCR.IC.
        movw    r0, #0xED14
        movt    r0, #0xE000
        movs    r1, #3
        lsls    r1, r1, #16
        str     r1, [r0]

        @ Fill both caches with the line containing target.
        movw    r5, #0x0080
        ldr     r3, [r5]
        ldr     r3, [r5]
        bl      target
        mov     r4, r0

        @ Replace "movs r0, #1" with "movs r0, #2" through the data port.
        movs    r0, #2
        strh    r0, [r5]
        dsb
        isb

        @ The write-through data cache must expose the patched halfword.
        ldr     r8, [r5]

        @ The instruction line must have been invalidated by the data write,
        @ so this call observes the patched instruction.
        bl      target
        mov     r6, r0

        movs    r7, #0x5A
        b       .

        .org    0x80
target:
        movs    r0, #1
        bx      lr

        .end
