`timescale 1ns/1ps

// Portable RAM storage backend for m3_axi_dual_port_ram.
//
// One array provides instruction reads, data reads, and byte-writable data
// writes. Synthesis attributes and vendor primitives belong in target-specific
// backends outside this common directory.
module m3_axi_ram_storage #(
    parameter FIRMWARE_HEX = "firmware.hex",
    parameter integer ADDRESS_WIDTH = 13,
    parameter LOAD_FIRMWARE = 1
) (
    input  wire                     clk,

    input  wire                     i_read_en,
    input  wire                     i_read_valid,
    input  wire [ADDRESS_WIDTH-1:0] i_read_address,
    output wire [31:0]              i_read_data,

    input  wire                     d_read_en,
    input  wire                     d_read_valid,
    input  wire [ADDRESS_WIDTH-1:0] d_read_address,
    output wire [31:0]              d_read_data,

    input  wire                     d_write_en,
    input  wire                     d_write_valid,
    input  wire [ADDRESS_WIDTH-1:0] d_write_address,
    input  wire [31:0]              d_write_data,
    input  wire [3:0]               d_write_strb
);
    localparam integer RAM_WORDS = 1 << ADDRESS_WIDTH;

    reg [31:0] mem_q [0:RAM_WORDS-1];

    reg [31:0] i_read_data_q;
    reg [31:0] d_read_data_q;

    initial begin
        if (LOAD_FIRMWARE)
            $readmemh(FIRMWARE_HEX, mem_q);
    end

    assign i_read_data = i_read_data_q;
    assign d_read_data = d_read_data_q;

    always @(posedge clk) begin
        if (i_read_en) begin
            if (i_read_valid)
                i_read_data_q <= mem_q[i_read_address];
            else
                i_read_data_q <= 32'b0;
        end
    end

    always @(posedge clk) begin
        if (d_write_en && d_write_valid) begin
            if (d_write_strb[0])
                mem_q[d_write_address][7:0] <= d_write_data[7:0];
            if (d_write_strb[1])
                mem_q[d_write_address][15:8] <= d_write_data[15:8];
            if (d_write_strb[2])
                mem_q[d_write_address][23:16] <= d_write_data[23:16];
            if (d_write_strb[3])
                mem_q[d_write_address][31:24] <= d_write_data[31:24];
        end

        if (d_read_en) begin
            if (d_read_valid)
                d_read_data_q <= mem_q[d_read_address];
            else
                d_read_data_q <= 32'b0;
        end
    end
endmodule
