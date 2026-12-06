#include "m3e.h"

static volatile uint32_t startup_data_probe = 0x13579BDFU;
static volatile uint32_t startup_bss_probe;

int main(void)
{
    m3e_uart_init(M3E_UART0, M3E_SYSCLK_HZ, 115200U);

    if ((startup_data_probe != 0x13579BDFU) ||
        (startup_bss_probe != 0U)) {
        m3e_uart_puts(M3E_UART0, "Startup failure");
        for (;;) {
            __NOP();
        }
    }

    m3e_uart_puts(M3E_UART0, "Hello world");

    for (;;) {
        __NOP();
    }
}
