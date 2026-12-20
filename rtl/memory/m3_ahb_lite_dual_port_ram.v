`timescale 1ns/1ps

// Parameterized byte-writable memory with independent AHB-Lite instruction and
// data ports. By default both 0x0000_0000 and 0x2000_0000 alias the same
// physical RAM. The alias controls let a board place a separate initialized
// boot RAM in the low vector window without also exposing it at 0x2000_0000.
//
// Each port accepts one AHB address phase at a time and returns one wait state
// while the synchronous storage backend performs a read. HWSTRB supplies the
// exact byte lanes for writes.
module m3_ahb_lite_dual_port_ram #(
    parameter FIRMWARE_HEX = "firmware.hex",
    parameter integer RAM_BYTES = 32768,
    parameter LOAD_FIRMWARE = 1,
    parameter ENABLE_LOW_ALIAS = 1,
    parameter ENABLE_HIGH_ALIAS = 1
) (
    input  wire        clk,
    input  wire        reset_n,

    input  wire [31:0] i_s_ahb_haddr,
    input  wire [2:0]  i_s_ahb_hsize,
    input  wire [1:0]  i_s_ahb_htrans,
    input  wire        i_s_ahb_hwrite,
    input  wire [3:0]  i_s_ahb_hprot,
    input  wire [31:0] i_s_ahb_hwdata,
    input  wire [3:0]  i_s_ahb_hstrb,
    input  wire        i_s_ahb_hready,
    output wire        i_s_ahb_hreadyout,
    output wire        i_s_ahb_hresp,
    output wire [31:0] i_s_ahb_hrdata,

    input  wire [31:0] d_s_ahb_haddr,
    input  wire [2:0]  d_s_ahb_hsize,
    input  wire [1:0]  d_s_ahb_htrans,
    input  wire        d_s_ahb_hwrite,
    input  wire [3:0]  d_s_ahb_hprot,
    input  wire [31:0] d_s_ahb_hwdata,
    input  wire [3:0]  d_s_ahb_hstrb,
    input  wire        d_s_ahb_hready,
    output wire        d_s_ahb_hreadyout,
    output wire        d_s_ahb_hresp,
    output wire [31:0] d_s_ahb_hrdata
);
    function integer address_width;
        input integer bytes;
        integer remaining;
        begin
            address_width = 0;
            for (remaining = bytes - 1; remaining > 0;
                 remaining = remaining >> 1)
                address_width = address_width + 1;
        end
    endfunction

    localparam integer RAM_ADDR_BITS = address_width(RAM_BYTES);
    localparam [1:0] PORT_IDLE    = 2'd0;
    localparam [1:0] PORT_PENDING = 2'd1;
    localparam [1:0] PORT_RESPONSE = 2'd2;

    function address_in_ram;
        input [31:0] address;
        reg   [31:0] window;
        begin
            window = address >> RAM_ADDR_BITS;
            address_in_ram =
                (ENABLE_LOW_ALIAS && (window == 32'd0)) ||
                (ENABLE_HIGH_ALIAS &&
                 (window == (32'h2000_0000 >> RAM_ADDR_BITS)));
        end
    endfunction

    reg [1:0]  i_state_q;
    reg [31:0] i_address_q;
    reg        i_write_q;
    reg        i_error_q;
    wire [31:0] i_read_data_q;

    reg [1:0]  d_state_q;
    reg [31:0] d_address_q;
    reg        d_write_q;
    reg        d_error_q;
    wire [31:0] d_read_data_q;

    wire i_transfer = i_s_ahb_htrans[1];
    wire d_transfer = d_s_ahb_htrans[1];
    wire i_accept =
        (i_state_q == PORT_IDLE) && i_s_ahb_hready && i_transfer;
    wire d_accept =
        (d_state_q == PORT_IDLE) && d_s_ahb_hready && d_transfer;

    wire i_address_error =
        !address_in_ram(i_s_ahb_haddr) || (i_s_ahb_hsize > 3'b010);
    wire d_address_error =
        !address_in_ram(d_s_ahb_haddr) || (d_s_ahb_hsize > 3'b010);

    assign i_s_ahb_hreadyout =
        (i_state_q == PORT_IDLE) ? 1'b1 :
        (i_state_q == PORT_RESPONSE) ? 1'b1 : 1'b0;
    assign i_s_ahb_hresp =
        (i_state_q == PORT_RESPONSE) ? i_error_q : 1'b0;
    assign i_s_ahb_hrdata =
        (i_state_q == PORT_RESPONSE) ? i_read_data_q : 32'b0;

    assign d_s_ahb_hreadyout =
        (d_state_q == PORT_IDLE) ? 1'b1 :
        (d_state_q == PORT_RESPONSE) ? 1'b1 : 1'b0;
    assign d_s_ahb_hresp =
        (d_state_q == PORT_RESPONSE) ? d_error_q : 1'b0;
    assign d_s_ahb_hrdata =
        (d_state_q == PORT_RESPONSE) ? d_read_data_q : 32'b0;

    wire [RAM_ADDR_BITS-1:2] i_memory_index =
        i_address_q[RAM_ADDR_BITS-1:2];
    wire [RAM_ADDR_BITS-1:2] d_memory_index =
        d_address_q[RAM_ADDR_BITS-1:2];
    wire i_read_en =
        (i_state_q == PORT_PENDING) && !i_write_q && !i_error_q;
    // Read the containing word for stores as well as loads. The storage
    // backend merges subword stores with this registered value and issues one
    // full-width RAM write, avoiding FPGA byte-enable inference differences.
    wire d_read_en =
        (d_state_q == PORT_PENDING) && !d_error_q;
    wire d_write_en =
        (d_state_q == PORT_RESPONSE) && d_write_q && !d_error_q;

    m3_ahb_ram_storage #(
        .FIRMWARE_HEX(FIRMWARE_HEX),
        .ADDRESS_WIDTH(RAM_ADDR_BITS - 2),
        .LOAD_FIRMWARE(LOAD_FIRMWARE)
    ) storage (
        .clk(clk),

        .i_read_en(i_read_en),
        .i_read_valid(!i_error_q),
        .i_read_address(i_memory_index),
        .i_read_data(i_read_data_q),

        .d_read_en(d_read_en),
        .d_read_valid(!d_error_q),
        .d_read_address(d_memory_index),
        .d_read_data(d_read_data_q),

        .d_write_en(d_write_en),
        .d_write_valid(!d_error_q),
        .d_write_address(d_memory_index),
        .d_write_data(d_s_ahb_hwdata),
        .d_write_strb(d_s_ahb_hstrb)
    );

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            i_state_q   <= PORT_IDLE;
            i_address_q <= 32'b0;
            i_write_q   <= 1'b0;
            i_error_q   <= 1'b0;
            d_state_q   <= PORT_IDLE;
            d_address_q <= 32'b0;
            d_write_q   <= 1'b0;
            d_error_q   <= 1'b0;
        end else begin
            case (i_state_q)
                PORT_IDLE: begin
                    if (i_accept) begin
                        i_address_q <= i_s_ahb_haddr;
                        i_write_q   <= i_s_ahb_hwrite;
                        i_error_q   <= i_address_error || i_s_ahb_hwrite;
                        i_state_q   <= PORT_PENDING;
                    end
                end
                PORT_PENDING: i_state_q <= PORT_RESPONSE;
                PORT_RESPONSE: i_state_q <= PORT_IDLE;
                default: i_state_q <= PORT_IDLE;
            endcase

            case (d_state_q)
                PORT_IDLE: begin
                    if (d_accept) begin
                        d_address_q <= d_s_ahb_haddr;
                        d_write_q   <= d_s_ahb_hwrite;
                        d_error_q   <= d_address_error;
                        d_state_q   <= PORT_PENDING;
                    end
                end
                PORT_PENDING: d_state_q <= PORT_RESPONSE;
                PORT_RESPONSE: d_state_q <= PORT_IDLE;
                default: d_state_q <= PORT_IDLE;
            endcase
        end
    end
endmodule
