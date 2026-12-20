#include "m3e.h"

#define READ_LENGTH 16U

static const uint8_t flash_vector_prefix[8] = {
    0x00U, 0x80U, 0x00U, 0x20U, /* Initial SP = 0x2000_8000 */
    0x81U, 0x00U, 0x01U, 0x00U, /* Reset_Handler = 0x0001_0081 */
};

static void print_hex_byte(uint8_t value)
{
    static const char digits[] = "0123456789ABCDEF";

    m3e_uart_putc(M3E_UART0, digits[(value >> 4) & 0xFU]);
    m3e_uart_putc(M3E_UART0, digits[value & 0xFU]);
}

int main(void)
{
    uint8_t data[READ_LENGTH];
    uint32_t index;
    uint32_t match = 1U;

    m3e_uart_init(M3E_UART0, M3E_SYSCLK_HZ, 115200U);

    // 20 MHz / (2 * 2) = 5 MHz SCLK. The W25Q64 QE bit is enabled by the
    // DAP programmer before this 6Bh quad-output read is launched.
    m3e_qspi_flash_init(M3E_SPI0, 2U);
    if (m3e_qspi_flash_read(M3E_SPI0, 0U, data, READ_LENGTH) != 0) {
        m3e_uart_puts(M3E_UART0, "QSPI flash read FAIL\r\n");
        for (;;) {
            __NOP();
        }
    }
    m3e_uart_puts(M3E_UART0, "QSPI 6Bh flash[0x000000]:");
    for (index = 0U; index < READ_LENGTH; index++) {
        m3e_uart_putc(M3E_UART0, ' ');
        print_hex_byte(data[index]);
    }
    m3e_uart_puts(M3E_UART0, "\r\n");

    for (index = 0U; index < sizeof(flash_vector_prefix); index++) {
        if (data[index] != flash_vector_prefix[index]) {
            match = 0U;
        }
    }

    if (match != 0U) {
        m3e_uart_puts(M3E_UART0, "QSPI flash read PASS\r\n");
    } else {
        m3e_uart_puts(M3E_UART0, "QSPI flash read FAIL\r\n");
    }

    for (;;) {
        __NOP();
    }
}
