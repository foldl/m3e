`timescale 1ns/1ps

// AHB-profile Zynq-7020 hello-world integration wrapper. The instruction
// cache is enabled but restricted to flash XIP, so RAM/ROM execution bypasses
// it while remaining observable through instr_cacheable.
module tb_z7020_hello;
    tb_tang_m3_soc_thumb2_uart #(
        .ENABLE_DEBUG(1),
        .ENABLE_CACHES(1),
        .ENABLE_DCACHE(0),
        .CACHE_FLASH_ONLY(1),
        .MEMFILE("impl/firmware.hex"),
        .CLOCK_HALF_NS(25.0),
        .UART_BIT_NS(8681)
    ) test();
endmodule

