`timescale 1ns/1ps

// Cache-enabled Zynq-7020 hello-world integration wrapper.
module tb_z7020_hello;
    tb_tang_m3_soc_thumb2_uart #(
        .ENABLE_DEBUG(1),
        .ENABLE_CACHES(1),
        .MEMFILE("impl/firmware_bytes.hex"),
        .CLOCK_HALF_NS(25.0),
        .UART_BIT_NS(8681)
    ) test();
endmodule

