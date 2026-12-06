    .syntax unified
    .cpu cortex-m3
    .thumb

    .section .isr_vector, "a", %progbits
    .align 2
    .global __isr_vector
__isr_vector:
    .word __stack_top
    .word Reset_Handler
    .word NMI_Handler
    .word HardFault_Handler
    .word MemManage_Handler
    .word BusFault_Handler
    .word UsageFault_Handler
    .word 0
    .word 0
    .word 0
    .word 0
    .word SVC_Handler
    .word DebugMon_Handler
    .word 0
    .word PendSV_Handler
    .word SysTick_Handler
    .word UART_IRQHandler
    .word QSPI_IRQHandler
    .word GPIO_IRQHandler
    .word IRQ3_Handler
    .word IRQ4_Handler
    .word IRQ5_Handler
    .word IRQ6_Handler
    .word IRQ7_Handler
    .word IRQ8_Handler
    .word IRQ9_Handler
    .word IRQ10_Handler
    .word IRQ11_Handler
    .word IRQ12_Handler
    .word IRQ13_Handler
    .word IRQ14_Handler
    .word IRQ15_Handler

    .section .text.Reset_Handler, "ax", %progbits
    .align 2
    .global Reset_Handler
    .type Reset_Handler, %function
    .thumb_func
Reset_Handler:
    ldr r0, =__data_load_start
    ldr r1, =__data_start
    ldr r2, =__data_end
.Lcopy_data:
    cmp r1, r2
    bcs .Lcopy_data_done
    ldr r3, [r0], #4
    str r3, [r1], #4
    b .Lcopy_data
.Lcopy_data_done:
    ldr r0, =__bss_start
    ldr r1, =__bss_end
    movs r2, #0
.Lzero_bss:
    cmp r0, r1
    bcs .Lzero_bss_done
    str r2, [r0], #4
    b .Lzero_bss
.Lzero_bss_done:
    bl SystemInit
    bl main
.Lmain_returned:
    b .Lmain_returned
    .size Reset_Handler, . - Reset_Handler

    .section .text.Default_Handler, "ax", %progbits
    .align 2
    .global Default_Handler
    .type Default_Handler, %function
    .thumb_func
Default_Handler:
    b Default_Handler
    .size Default_Handler, . - Default_Handler

    .weak NMI_Handler
    .thumb_set NMI_Handler, Default_Handler
    .weak HardFault_Handler
    .thumb_set HardFault_Handler, Default_Handler
    .weak MemManage_Handler
    .thumb_set MemManage_Handler, Default_Handler
    .weak BusFault_Handler
    .thumb_set BusFault_Handler, Default_Handler
    .weak UsageFault_Handler
    .thumb_set UsageFault_Handler, Default_Handler
    .weak SVC_Handler
    .thumb_set SVC_Handler, Default_Handler
    .weak DebugMon_Handler
    .thumb_set DebugMon_Handler, Default_Handler
    .weak PendSV_Handler
    .thumb_set PendSV_Handler, Default_Handler
    .weak SysTick_Handler
    .thumb_set SysTick_Handler, Default_Handler
    .weak UART_IRQHandler
    .thumb_set UART_IRQHandler, Default_Handler
    .weak QSPI_IRQHandler
    .thumb_set QSPI_IRQHandler, Default_Handler
    .weak GPIO_IRQHandler
    .thumb_set GPIO_IRQHandler, Default_Handler
    .weak IRQ3_Handler
    .thumb_set IRQ3_Handler, Default_Handler
    .weak IRQ4_Handler
    .thumb_set IRQ4_Handler, Default_Handler
    .weak IRQ5_Handler
    .thumb_set IRQ5_Handler, Default_Handler
    .weak IRQ6_Handler
    .thumb_set IRQ6_Handler, Default_Handler
    .weak IRQ7_Handler
    .thumb_set IRQ7_Handler, Default_Handler
    .weak IRQ8_Handler
    .thumb_set IRQ8_Handler, Default_Handler
    .weak IRQ9_Handler
    .thumb_set IRQ9_Handler, Default_Handler
    .weak IRQ10_Handler
    .thumb_set IRQ10_Handler, Default_Handler
    .weak IRQ11_Handler
    .thumb_set IRQ11_Handler, Default_Handler
    .weak IRQ12_Handler
    .thumb_set IRQ12_Handler, Default_Handler
    .weak IRQ13_Handler
    .thumb_set IRQ13_Handler, Default_Handler
    .weak IRQ14_Handler
    .thumb_set IRQ14_Handler, Default_Handler
    .weak IRQ15_Handler
    .thumb_set IRQ15_Handler, Default_Handler
