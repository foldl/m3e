    .syntax unified
    .cpu cortex-m3
    .thumb

    .section .isr_vector, "a", %progbits
    .align 2
    .global __isr_vector
__isr_vector:
    .word 0x20008000
    .word Boot_Handler

    .section .text, "ax", %progbits
    .align 2
    .global Boot_Handler
    .type Boot_Handler, %function
    .thumb_func
Boot_Handler:
    ldr r0, =0x00010000
    ldr sp, [r0]

    ldr r1, =0xE000ED08
    str r0, [r1]

    ldr r1, [r0, #4]

    @ Enable the instruction cache before entering the W25Q64 image.
    ldr r2, =0xE000ED14
    ldr r3, [r2]
    orr r3, r3, #(1 << 17)
    str r3, [r2]
    dsb
    isb

    bx r1
    .size Boot_Handler, . - Boot_Handler

    .ltorg
