#include "m3e/uart.h"

static uint32_t baud_divisor(uint32_t clock_hz, uint32_t baudrate)
{
    uint32_t divisor;

    if ((clock_hz == 0U) || (baudrate == 0U)) {
        return 1U;
    }

    divisor = (clock_hz + (baudrate / 2U)) / baudrate;
    if (divisor == 0U) {
        divisor = 1U;
    } else if (divisor > 0xFFFFU) {
        divisor = 0xFFFFU;
    }
    return divisor;
}

void m3e_uart_init(M3E_UART_TypeDef *uart,
                   uint32_t clock_hz,
                   uint32_t baudrate)
{
    if (uart == 0) {
        return;
    }

    uart->CONTROL = 0U;
    uart->BAUDDIV = baud_divisor(clock_hz, baudrate);
    uart->IRQ_ENABLE = 0U;
    uart->CONTROL = M3E_UART_CONTROL_ENABLE |
                    M3E_UART_CONTROL_TX_ENABLE |
                    M3E_UART_CONTROL_RX_ENABLE;
}

void m3e_uart_putc(M3E_UART_TypeDef *uart, char value)
{
    if (uart == 0) {
        return;
    }

    uart->DATA = (uint8_t)value;

    // Pace writes so the 16-byte FIFO cannot fill. The educational UART's
    // TX_FULL/TX_EMPTY flags can stick after a burst, while the serializer
    // itself continues normally once it has been given idle time.
    for (volatile uint32_t delay = 0U; delay < 2000U; delay++) {
        __NOP();
    }
}

void m3e_uart_write(M3E_UART_TypeDef *uart,
                    const char *data,
                    uint32_t length)
{
    uint32_t index;

    if ((uart == 0) || (data == 0)) {
        return;
    }

    for (index = 0U; index < length; index++) {
        m3e_uart_putc(uart, data[index]);
    }
}

__attribute__((optimize("O0")))
void m3e_uart_puts(M3E_UART_TypeDef *uart, const char *text)
{
    uint32_t index = 0U;

    if ((uart == 0) || (text == 0)) {
        return;
    }

    while (text[index] != '\0') {
        m3e_uart_putc(uart, text[index]);
        index++;
    }
}
