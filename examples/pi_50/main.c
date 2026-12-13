#include "m3e.h"

#define PI_DECIMAL_DIGITS 50U
#define SPIGOT_LENGTH ((PI_DECIMAL_DIGITS * 10U) / 3U + 2U)
#define GENERATED_DIGITS (PI_DECIMAL_DIGITS + 3U)

static volatile uint32_t spigot[SPIGOT_LENGTH] = {
    [0 ... SPIGOT_LENGTH - 1U] = 2U
};
static volatile uint32_t generated_words[(GENERATED_DIGITS + 3U) / 4U]
    __attribute__((section(".data")));

__attribute__((noinline, optimize("O0")))
static uint32_t multiply_small(uint32_t value, uint32_t factor)
{
    uint32_t result = 0U;

    while (factor != 0U) {
        result += value;
        factor--;
    }
    return result;
}

__attribute__((noinline, optimize("O0")))
static uint32_t divide_small(uint32_t value,
                             uint32_t divisor,
                             uint32_t *remainder)
{
    uint32_t quotient = 0U;

    while (value >= divisor) {
        value -= divisor;
        quotient++;
    }
    *remainder = value;
    return quotient;
}

__attribute__((noinline, optimize("O0")))
static void append_digit(uint32_t *count, uint32_t digit)
{
    uint32_t index = *count;

    if (*count < GENERATED_DIGITS) {
        uint32_t word_index = index >> 2;
        uint32_t shift = (index & 3U) * 8U;
        uint32_t mask = 0xFFU << shift;
        uint32_t value = (uint32_t)('0' + digit) << shift;
        generated_words[word_index] =
            (generated_words[word_index] & ~mask) | value;
    }
    (*count)++;
}

__attribute__((noinline, optimize("O0")))
static void calculate_pi_digits(void)
{
    uint32_t generated_count = 0U;
    uint32_t pending_nines = 0U;
    uint32_t preceding = 0U;
    uint32_t index;
    uint32_t column;

    for (column = 0U; column < PI_DECIMAL_DIGITS + 1U; column++) {
        uint32_t carry = 0U;
        uint32_t units;
        volatile uint32_t *element = &spigot[SPIGOT_LENGTH - 1U];

        for (index = SPIGOT_LENGTH; index != 0U; index--) {
            uint32_t value =
                10U * (*element) +
                multiply_small(carry, index);
            uint32_t denominator = 2U * index - 1U;
            uint32_t remainder;

            carry = divide_small(value, denominator, &remainder);
            *element = remainder;
            element--;
        }

        units = 0U;
        while (carry >= 10U) {
            carry -= 10U;
            units++;
        }
        spigot[0] = carry;
        carry = units;

        if (carry == 9U) {
            pending_nines++;
        } else {
            uint32_t output_digit;
            uint32_t repeat_digit;

            if (carry == 10U) {
                output_digit = preceding + 1U;
                repeat_digit = 0U;
                preceding = 0U;
            } else {
                output_digit = preceding;
                repeat_digit = 9U;
                preceding = carry;
            }

            append_digit(&generated_count, output_digit);
            while (pending_nines != 0U) {
                append_digit(&generated_count, repeat_digit);
                pending_nines--;
            }
        }
    }

    append_digit(&generated_count, preceding);
}

__attribute__((optimize("O0")))
int main(void)
{
    uint32_t index;

    m3e_uart_init(M3E_UART0, M3E_SYSCLK_HZ, 115200U);
    calculate_pi_digits();

    m3e_uart_puts(M3E_UART0, "Pi (50 decimal places): 3.");
    for (index = 0U; index < PI_DECIMAL_DIGITS; index++) {
        uint32_t digit_index = index + 2U;
        uint32_t word = generated_words[digit_index >> 2];
        uint32_t shift = (digit_index & 3U) * 8U;

        m3e_uart_putc(M3E_UART0, (char)((word >> shift) & 0xFFU));
    }
    m3e_uart_puts(M3E_UART0, "\r\n");

    for (;;) {
        __NOP();
    }
}
