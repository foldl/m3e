#ifndef M3E_SPI_H
#define M3E_SPI_H

#include <stdint.h>

#include "m3e/device.h"

#define M3E_SPI_CONTROL_ENABLE       (1UL << 0)
#define M3E_SPI_CONTROL_4WIRE        (1UL << 24)
#define M3E_SPI_CONTROL_FLASH_ORDER  (1UL << 25)

#define M3E_SPI_STATUS_BUSY          (1UL << 0)
#define M3E_SPI_STATUS_DONE          (1UL << 1)
#define M3E_SPI_STATUS_TX_EMPTY      (1UL << 2)
#define M3E_SPI_STATUS_TX_FULL       (1UL << 3)
#define M3E_SPI_STATUS_RX_EMPTY      (1UL << 4)
#define M3E_SPI_STATUS_RX_FULL       (1UL << 5)
#define M3E_SPI_STATUS_COMMAND_ERROR (1UL << 6)

typedef struct {
    uint8_t  opcode;
    uint32_t address;
    uint8_t  length;
    uint8_t  mode;
    uint8_t  dummy_cycles;
    uint8_t  read_data;
    uint8_t  command_lanes; /* 0=1 lane, 1=2 lanes, 2=4 lanes */
    uint8_t  address_lanes;
    uint8_t  data_lanes;
    uint8_t  address_bytes; /* 0 selects legacy 4-byte addresses */
} M3E_SPI_Transfer;

void m3e_spi_init(M3E_QSPI_TypeDef *spi,
                  uint32_t clock_div,
                  uint8_t mode);
int m3e_spi_transfer(M3E_QSPI_TypeDef *spi,
                     const M3E_SPI_Transfer *transfer,
                     const uint8_t *tx_data,
                     uint8_t *rx_data);
void m3e_qspi_flash_init(M3E_QSPI_TypeDef *spi, uint32_t clock_div);
int m3e_qspi_flash_read(M3E_QSPI_TypeDef *spi,
                        uint32_t address,
                        uint8_t *data,
                        uint8_t length);

#endif
