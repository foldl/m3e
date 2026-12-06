#ifndef M3E_UART_H
#define M3E_UART_H

#include <stdint.h>

#include "m3e/device.h"

#define M3E_UART_STATUS_TX_FULL       (1UL << 0)
#define M3E_UART_STATUS_TX_EMPTY      (1UL << 1)
#define M3E_UART_STATUS_RX_FULL       (1UL << 2)
#define M3E_UART_STATUS_RX_EMPTY      (1UL << 3)
#define M3E_UART_STATUS_RX_OVERRUN    (1UL << 14)
#define M3E_UART_STATUS_RX_FRAME_ERR  (1UL << 15)
#define M3E_UART_STATUS_TX_DROP       (1UL << 16)

#define M3E_UART_CONTROL_ENABLE       (1UL << 0)
#define M3E_UART_CONTROL_TX_ENABLE    (1UL << 1)
#define M3E_UART_CONTROL_RX_ENABLE    (1UL << 2)

void m3e_uart_init(M3E_UART_TypeDef *uart,
                   uint32_t clock_hz,
                   uint32_t baudrate);
void m3e_uart_putc(M3E_UART_TypeDef *uart, char value);
void m3e_uart_write(M3E_UART_TypeDef *uart,
                    const char *data,
                    uint32_t length);
void m3e_uart_puts(M3E_UART_TypeDef *uart, const char *text);

#endif
