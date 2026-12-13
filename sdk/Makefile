REPO_ROOT := $(abspath $(CURDIR)/..)
APP_DIR ?= $(REPO_ROOT)/examples/hello_world
BUILD_DIR ?= $(REPO_ROOT)/build/hello_world
OUT_STEM ?= $(BUILD_DIR)/firmware
FIRMWARE_HEX ?= $(BUILD_DIR)/firmware.hex
FIRMWARE_BYTES_HEX ?= $(BUILD_DIR)/firmware_bytes.hex

CROSS_COMPILE ?= arm-none-eabi-
CC := $(CROSS_COMPILE)gcc
OBJCOPY := $(CROSS_COMPILE)objcopy
SIZE := $(CROSS_COMPILE)size
PYTHON ?= python3
SYSCLK_HZ ?= 13500000UL
LDSCRIPT ?= linker/m3e.ld

ifeq ($(strip $(CMSIS_DIR)),)
ifeq ($(filter clean,$(MAKECMDGOALS)),)
$(error CMSIS_DIR must point to the CMSIS Include directory)
endif
endif

CFLAGS := -mcpu=cortex-m3 -mthumb -std=c11 -Os -g3 \
	-ffreestanding -fno-builtin -fno-common \
	-ffunction-sections -fdata-sections \
	-Wall -Wextra -Werror \
	-DM3E_SYSCLK_HZ=$(SYSCLK_HZ) \
	-Iinclude -I$(CMSIS_DIR) -I$(APP_DIR)
LDFLAGS := -mcpu=cortex-m3 -mthumb -nostdlib -nostartfiles \
	-T$(LDSCRIPT) -Wl,--gc-sections \
	-Wl,-Map=$(OUT_STEM).map

APP_SOURCES := $(wildcard $(APP_DIR)/*.c)
APP_OBJECTS := $(addprefix $(BUILD_DIR)/,$(notdir $(APP_SOURCES:.c=.o)))
SDK_OBJECTS := $(BUILD_DIR)/startup_cortex_m3.o \
	$(BUILD_DIR)/system_m3e.o \
	$(BUILD_DIR)/m3e_spi.o \
	$(BUILD_DIR)/m3e_uart.o
OBJECTS := $(SDK_OBJECTS) $(APP_OBJECTS)
CONFIG_STAMP := $(BUILD_DIR)/.build-config

.PHONY: all clean size FORCE

all: $(FIRMWARE_HEX) $(FIRMWARE_BYTES_HEX) size

$(BUILD_DIR):
	mkdir -p $@

$(CONFIG_STAMP): FORCE | $(BUILD_DIR)
	@printf '%s\n' '$(CC) $(CFLAGS) $(LDFLAGS)' > $@.tmp
	@if ! cmp -s $@.tmp $@; then mv $@.tmp $@; else rm $@.tmp; fi

$(OBJECTS): $(CONFIG_STAMP)

$(BUILD_DIR)/startup_cortex_m3.o: src/startup_cortex_m3.S | $(BUILD_DIR)
	$(CC) $(CFLAGS) -c $< -o $@

$(BUILD_DIR)/system_m3e.o: src/system_m3e.c | $(BUILD_DIR)
	$(CC) $(CFLAGS) -c $< -o $@

$(BUILD_DIR)/m3e_uart.o: src/m3e_uart.c | $(BUILD_DIR)
	$(CC) $(CFLAGS) -c $< -o $@

$(BUILD_DIR)/m3e_spi.o: src/m3e_spi.c | $(BUILD_DIR)
	$(CC) $(CFLAGS) -c $< -o $@

$(BUILD_DIR)/%.o: $(APP_DIR)/%.c | $(BUILD_DIR)
	$(CC) $(CFLAGS) -c $< -o $@

$(OUT_STEM).elf: $(OBJECTS) linker/m3e.ld
	$(CC) $(LDFLAGS) $(OBJECTS) -lgcc -o $@

$(OUT_STEM).bin: $(OUT_STEM).elf
	$(OBJCOPY) -O binary $< $@

$(FIRMWARE_HEX) $(FIRMWARE_BYTES_HEX): $(OUT_STEM).bin tools/bin_to_hex.py
	$(PYTHON) tools/bin_to_hex.py $(OUT_STEM).bin \
		$(FIRMWARE_HEX) $(FIRMWARE_BYTES_HEX)

size: $(OUT_STEM).elf
	$(SIZE) $<

clean:
	rm -rf $(BUILD_DIR)

FORCE:
