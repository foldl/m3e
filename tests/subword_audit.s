        .syntax unified
        .thumb
        .cpu cortex-m3

        .section .text
        .word   0x20000800
        .word   reset_handler + 1

reset_handler:
        adr     r11, results

        // F8xx register-offset word, byte, halfword, and shifted word loads.
        adr     r0, f8_data
        movs    r1, #0
        ldr.w   r2, [r0, r1]
        str.w   r2, [r11, #0]
        movs    r1, #4
        ldrb.w  r3, [r0, r1]
        str.w   r3, [r11, #4]
        movs    r1, #6
        ldrh.w  r4, [r0, r1]
        str.w   r4, [r11, #8]
        movs    r1, #2
        ldr.w   r5, [r0, r1, lsl #2]
        str.w   r5, [r11, #12]

        // F9xx signed immediate and register-offset byte/halfword loads.
        adr     r0, signed_data
        ldrsb.w r5, [r0, #0]
        str.w   r5, [r11, #16]
        ldrsh.w r6, [r0, #2]
        str.w   r6, [r11, #20]
        movs    r1, #1
        ldrsb.w r7, [r0, r1]
        str.w   r7, [r11, #24]
        movs    r1, #2
        ldrsh.w r8, [r0, r1]
        str.w   r8, [r11, #28]

        // Unaligned halfwords at offsets one and three.
        adr     r0, half_one
        movw    r1, #0xBEEF
        strh.w  r1, [r0, #1]
        ldrh.w  r2, [r0, #1]
        str.w   r2, [r11, #32]

        adr     r0, half_three
        movw    r1, #0xABCD
        strh.w  r1, [r0, #3]
        ldrh.w  r3, [r0, #3]
        str.w   r3, [r11, #36]

        // Unaligned words at offsets one, two, and three.
        adr     r0, word_one
        movw    r4, #0x3344
        movt    r4, #0x1122
        str.w   r4, [r0, #1]
        ldr.w   r5, [r0, #1]
        str.w   r5, [r11, #40]

        adr     r0, word_two
        movw    r4, #0x7788
        movt    r4, #0x5566
        str.w   r4, [r0, #2]
        ldr.w   r6, [r0, #2]
        str.w   r6, [r11, #44]

        adr     r0, word_three
        movw    r4, #0xC3D4
        movt    r4, #0xA1B2
        str.w   r4, [r0, #3]
        ldr.w   r7, [r0, #3]
        str.w   r7, [r11, #48]

        // Scalar PPB subword stores must shift data with the strobes.
        movw    r0, #0xE008
        movt    r0, #0xE000
        movs    r1, #0x5A
        strb.w  r1, [r0, #1]
        movw    r1, #0xA55A
        strh.w  r1, [r0, #2]

        movs    r7, #0x55
done:
        b       done

        .org    0x200
f8_data:
        .word   0x11223344
        .byte   0x5A, 0x00
        .hword  0x7788
        .word   0x55667788

        .org    0x220
signed_data:
        .byte   0x80, 0x81
        .hword  0x8000

        .org    0x240
half_one:
        .byte   0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17
half_three:
        .byte   0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27
word_one:
        .byte   0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37
word_two:
        .byte   0x40, 0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47
word_three:
        .byte   0x50, 0x51, 0x52, 0x53, 0x54, 0x55, 0x56, 0x57

        .org    0x300
results:
        .space  52

        .end
