        .syntax unified
        .thumb
        .cpu cortex-m3

        .section .text
        .word   0x00000800
        .word   reset_handler + 1

reset_handler:
        movs    r0, #0x33
        svc     #0
        movs    r7, #0x55
        b       .

        .org    0x2c
        .word   svc_handler + 1

        .org    0x40
svc_handler:
        adr     r0, return_value
        ldr.w   pc, [r0]

        .org    0x80
return_value:
        .word   0xFFFFFFF9

        .end

