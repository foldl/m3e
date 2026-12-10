#include "m3e/spi.h"

#define SPI_TIMEOUT_CYCLES 1000000UL

void m3e_spi_init(M3E_QSPI_TypeDef *spi,
                  uint32_t clock_div,
                  uint8_t mode)
{
    if (spi == 0) {
        return;
    }

    spi->CONTROL = 0U;
    spi->CLOCK_DIV = clock_div;
    spi->IRQ_ENABLE = 0U;
    spi->IRQ_STATUS = 0x3U;
    spi->STATUS = M3E_SPI_STATUS_DONE | M3E_SPI_STATUS_COMMAND_ERROR;
    spi->CONTROL = M3E_SPI_CONTROL_ENABLE |
                   M3E_SPI_CONTROL_4WIRE |
                   ((uint32_t)(mode & 0x3U) << 16);
}

int m3e_spi_transfer(M3E_QSPI_TypeDef *spi,
                     const M3E_SPI_Transfer *transfer,
                     const uint8_t *tx_data,
                     uint8_t *rx_data)
{
    uint32_t index;
    uint32_t timeout;
    uint32_t status;
    uint32_t command;

    if ((spi == 0) || (transfer == 0) ||
        (transfer->length == 0U) || (transfer->length > 16U)) {
        return -1;
    }
    if (!transfer->read_data && (tx_data == 0)) {
        return -1;
    }
    if (transfer->read_data && (rx_data == 0)) {
        return -1;
    }

    spi->STATUS = M3E_SPI_STATUS_DONE | M3E_SPI_STATUS_COMMAND_ERROR;
    for (index = 0U; index < transfer->length; index++) {
        spi->TX_DATA = tx_data != 0 ? tx_data[index] : 0U;
    }

    spi->ADDRESS = transfer->address;
    spi->LENGTH = transfer->length;
    command = ((uint32_t)transfer->dummy_cycles << 24) |
              ((uint32_t)(transfer->mode & 0x3U) << 22) |
              ((uint32_t)transfer->opcode << 8) |
              ((uint32_t)(transfer->read_data != 0U) << 1) |
              1U;
    spi->COMMAND = command;

    timeout = SPI_TIMEOUT_CYCLES;
    do {
        status = spi->STATUS;
    } while (((status & M3E_SPI_STATUS_BUSY) != 0U) && (--timeout != 0U));

    status = spi->STATUS;
    if ((timeout == 0U) ||
        ((status & M3E_SPI_STATUS_DONE) == 0U) ||
        ((status & M3E_SPI_STATUS_COMMAND_ERROR) != 0U)) {
        return -1;
    }

    if (transfer->read_data) {
        for (index = 0U; index < transfer->length; index++) {
            rx_data[index] = (uint8_t)spi->RX_DATA;
        }
    }

    spi->STATUS = M3E_SPI_STATUS_DONE;
    return 0;
}
