#include "m3e.h"

#define DAP_RESULT_BASE 0x20007000U

static volatile uint32_t data_probe = 0xA5C35A3CU;
static volatile uint32_t bss_probe;

int main(void)
{
    volatile uint32_t *result = (volatile uint32_t *)DAP_RESULT_BASE;
    uint32_t counter = 0U;

    m3e_uart_init(M3E_UART0, M3E_SYSCLK_HZ, 115200U);

    result[0] = 0xD00DFEEDU;
    result[1] = data_probe;
    result[2] = bss_probe;
    result[3] = 0U;

    m3e_uart_puts(M3E_UART0, "DAP RAM RUN\r\n");

    for (;;) {
        counter++;
        result[3] = counter;
        __NOP();
    }
}
