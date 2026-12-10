#ifndef M3E_DEVICE_H
#define M3E_DEVICE_H

#include <stdint.h>

/*
 * Device configuration consumed by CMSIS-Core for Cortex-M3.
 *
 * The M3E exception controller stores all eight architectural priority bits.
 * The MPU is present in the reusable SoC, although resource-reduced FPGA
 * profiles may compile it out.
 */
#ifndef __CM3_REV
#define __CM3_REV 0x0200U
#endif

#ifndef __MPU_PRESENT
#define __MPU_PRESENT 1U
#endif

#ifndef __NVIC_PRIO_BITS
#define __NVIC_PRIO_BITS 8U
#endif

#ifndef __Vendor_SysTickConfig
#define __Vendor_SysTickConfig 0U
#endif

typedef enum {
    NonMaskableInt_IRQn = -14,
    HardFault_IRQn = -13,
    MemoryManagement_IRQn = -12,
    BusFault_IRQn = -11,
    UsageFault_IRQn = -10,
    SVCall_IRQn = -5,
    DebugMonitor_IRQn = -4,
    PendSV_IRQn = -2,
    SysTick_IRQn = -1,
    M3E_UART_IRQn = 0,
    M3E_QSPI_IRQn = 1,
    M3E_GPIO_IRQn = 2
} IRQn_Type;

#include <core_cm3.h>

#ifndef M3E_SYSCLK_HZ
#define M3E_SYSCLK_HZ 13500000UL
#endif

#define M3E_UART0_BASE 0xE0041000UL
#define M3E_QSPI0_BASE 0x40000000UL

typedef struct {
    volatile uint32_t DATA;
    volatile uint32_t STATUS;
    volatile uint32_t CONTROL;
    volatile uint32_t BAUDDIV;
    volatile uint32_t IRQ_ENABLE;
    volatile uint32_t IRQ_STATUS;
} M3E_UART_TypeDef;

#define M3E_UART0 ((M3E_UART_TypeDef *)M3E_UART0_BASE)

typedef struct {
    volatile uint32_t CONTROL;
    volatile uint32_t STATUS;
    volatile uint32_t CLOCK_DIV;
    volatile uint32_t COMMAND;
    volatile uint32_t ADDRESS;
    volatile uint32_t LENGTH;
    volatile uint32_t TX_DATA;
    volatile uint32_t RX_DATA;
    volatile uint32_t IRQ_ENABLE;
    volatile uint32_t IRQ_STATUS;
} M3E_QSPI_TypeDef;

#define M3E_SPI0 ((M3E_QSPI_TypeDef *)M3E_QSPI0_BASE)

#endif
