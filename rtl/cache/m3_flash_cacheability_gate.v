`timescale 1ns/1ps

// Restrict instruction caching to a flash execute-in-place window. The core
// still executes normally from boot RAM and system RAM; those fetches simply
// bypass the instruction cache.
module m3_flash_cacheability_gate #(
    parameter [31:0] FLASH_BASE = 32'h0001_0000,
    parameter [31:0] FLASH_END  = 32'h0081_0000
) (
    input  wire        requested,
    input  wire [31:0] address,
    output wire        cacheable
);
    assign cacheable =
        requested && (address >= FLASH_BASE) && (address < FLASH_END);
endmodule
