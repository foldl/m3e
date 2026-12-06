`timescale 1ns/1ps

// Parameterized byte-writable memory with independent AXI4 instruction and data
// ports. The instruction port is read-only; the data port supports reads and
// writes. Both 0x0000_0000 and 0x2000_0000 alias the same physical RAM so the
// Cortex-M3 can boot from its required low vector table and run from SRAM.
module m3_axi_dual_port_ram #(
    parameter FIRMWARE_HEX = "firmware.hex",
    parameter integer RAM_BYTES = 32768,
    parameter LOAD_FIRMWARE = 1
) (
    input  wire        clk,
    input  wire        reset_n,

    // Instruction AXI4 slave.
    input  wire [0:0]  i_s_awid,
    input  wire [31:0] i_s_awaddr,
    input  wire [3:0]  i_s_awlen,
    input  wire [2:0]  i_s_awsize,
    input  wire [1:0]  i_s_awburst,
    input  wire [2:0]  i_s_awprot,
    input  wire        i_s_awvalid,
    output wire        i_s_awready,
    input  wire [31:0] i_s_wdata,
    input  wire [3:0]  i_s_wstrb,
    input  wire        i_s_wlast,
    input  wire        i_s_wvalid,
    output wire        i_s_wready,
    output wire [0:0]  i_s_bid,
    output wire [1:0]  i_s_bresp,
    output wire        i_s_bvalid,
    input  wire        i_s_bready,

    input  wire [0:0]  i_s_arid,
    input  wire [31:0] i_s_araddr,
    input  wire [3:0]  i_s_arlen,
    input  wire [2:0]  i_s_arsize,
    input  wire [1:0]  i_s_arburst,
    input  wire [2:0]  i_s_arprot,
    input  wire        i_s_arvalid,
    output wire        i_s_arready,
    output wire [0:0]  i_s_rid,
    output wire [31:0] i_s_rdata,
    output wire [1:0]  i_s_rresp,
    output wire        i_s_rlast,
    output wire        i_s_rvalid,
    input  wire        i_s_rready,

    // Data AXI4 slave.
    input  wire [0:0]  d_s_awid,
    input  wire [31:0] d_s_awaddr,
    input  wire [3:0]  d_s_awlen,
    input  wire [2:0]  d_s_awsize,
    input  wire [1:0]  d_s_awburst,
    input  wire [2:0]  d_s_awprot,
    input  wire        d_s_awvalid,
    output wire        d_s_awready,
    input  wire [31:0] d_s_wdata,
    input  wire [3:0]  d_s_wstrb,
    input  wire        d_s_wlast,
    input  wire        d_s_wvalid,
    output wire        d_s_wready,
    output wire [0:0]  d_s_bid,
    output wire [1:0]  d_s_bresp,
    output wire        d_s_bvalid,
    input  wire        d_s_bready,

    input  wire [0:0]  d_s_arid,
    input  wire [31:0] d_s_araddr,
    input  wire [3:0]  d_s_arlen,
    input  wire [2:0]  d_s_arsize,
    input  wire [1:0]  d_s_arburst,
    input  wire [2:0]  d_s_arprot,
    input  wire        d_s_arvalid,
    output wire        d_s_arready,
    output wire [0:0]  d_s_rid,
    output wire [31:0] d_s_rdata,
    output wire [1:0]  d_s_rresp,
    output wire        d_s_rlast,
    output wire        d_s_rvalid,
    input  wire        d_s_rready
);
    localparam [1:0] AXI_OKAY   = 2'b00;
    localparam [1:0] AXI_SLVERR = 2'b10;
    localparam [1:0] AXI_INCR   = 2'b01;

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

    function address_in_ram;
        input [31:0] address;
        reg   [31:0] window;
        begin
            window = address >> RAM_ADDR_BITS;
            address_in_ram =
                (window == 32'd0) ||
                (window == (32'h2000_0000 >> RAM_ADDR_BITS));
        end
    endfunction

    function burst_in_ram;
        input [31:0] address;
        input [3:0]  length;
        reg   [32:0] last_byte;
        begin
            last_byte = {1'b0, address} +
                        (({29'b0, length} + 33'd1) << 2) - 33'd1;
            burst_in_ram =
                address_in_ram(address) &&
                !last_byte[32] &&
                address_in_ram(last_byte[31:0]);
        end
    endfunction

    // Instruction port. The Cortex-M3 instruction path never issues writes,
    // but all AXI write channels must still terminate cleanly.
    reg        i_valid_q;
    reg        i_error_q;
    reg [31:0] i_address_q;
    reg [3:0]  i_beats_left_q;
    wire [31:0] i_rdata_q;

    wire i_accept = i_s_arvalid && i_s_arready;
    wire i_consume = i_valid_q && i_s_rready;
    wire i_fetch_next = i_consume && (i_beats_left_q != 4'd0);
    wire [31:0] i_memory_address =
        i_accept ? i_s_araddr : i_address_q;
    wire [RAM_ADDR_BITS-1:2] i_memory_index =
        i_memory_address[RAM_ADDR_BITS-1:2];
    wire i_read_address_valid = address_in_ram(i_memory_address);
    wire i_burst_valid =
        burst_in_ram(i_s_araddr, i_s_arlen) &&
        (i_s_arsize == 3'd2) &&
        (i_s_arburst == AXI_INCR);

    assign i_s_awready = 1'b0;
    assign i_s_wready  = 1'b0;
    assign i_s_bid     = 1'b0;
    assign i_s_bresp   = AXI_SLVERR;
    assign i_s_bvalid  = 1'b0;

    assign i_s_arready = !i_valid_q;
    assign i_s_rid     = 1'b0;
    assign i_s_rdata   = i_rdata_q;
    assign i_s_rresp   = i_error_q ? AXI_SLVERR : AXI_OKAY;
    assign i_s_rlast   = (i_beats_left_q == 4'd0);
    assign i_s_rvalid  = i_valid_q;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            i_valid_q      <= 1'b0;
            i_error_q      <= 1'b0;
            i_address_q    <= 32'b0;
            i_beats_left_q <= 4'b0;
        end else if (i_accept) begin
            i_valid_q      <= 1'b1;
            i_error_q      <= !i_burst_valid;
            i_address_q    <= i_s_araddr;
            i_beats_left_q <= i_s_arlen;
        end else if (i_consume) begin
            if (i_beats_left_q == 4'd0) begin
                i_valid_q <= 1'b0;
            end else begin
                i_address_q    <= i_address_q + 32'd4;
                i_beats_left_q <= i_beats_left_q - 4'd1;
            end
        end
    end

    // Data port. Read and write requests are serialized on the physical data
    // memory port; AXI read and write channels are accepted independently.
    reg        d_r_valid_q;
    reg        d_r_error_q;
    reg [31:0] d_r_address_q;
    reg [3:0]  d_r_beats_left_q;
    wire [31:0] d_rdata_q;

    reg        d_aw_pending_q;
    reg        d_w_error_q;
    reg [31:0] d_w_address_q;
    reg [3:0]  d_w_beats_left_q;
    reg        d_bvalid_q;
    reg [1:0]  d_bresp_q;

    wire d_r_accept = d_s_arvalid && d_s_arready;
    wire d_r_consume = d_r_valid_q && d_s_rready;
    wire d_r_fetch_next = d_r_consume && (d_r_beats_left_q != 4'd0);
    wire d_aw_accept = d_s_awvalid && d_s_awready;
    wire d_w_fire = d_s_wvalid && d_s_wready;
    wire d_mem_read_en =
        (d_r_accept || d_r_fetch_next) && !d_w_fire;

    wire d_r_burst_valid =
        burst_in_ram(d_s_araddr, d_s_arlen) &&
        (d_s_arsize == 3'd2) &&
        (d_s_arburst == AXI_INCR);
    wire d_w_burst_valid =
        burst_in_ram(d_s_awaddr, d_s_awlen) &&
        (d_s_awsize == 3'd2) &&
        (d_s_awburst == AXI_INCR);
    wire d_w_beat_valid = address_in_ram(d_w_address_q);

    wire [31:0] d_r_memory_address =
        d_r_accept ? d_s_araddr : d_r_address_q;
    wire [RAM_ADDR_BITS-1:2] d_r_memory_index =
        d_r_memory_address[RAM_ADDR_BITS-1:2];
    wire [RAM_ADDR_BITS-1:2] d_w_memory_index =
        d_w_address_q[RAM_ADDR_BITS-1:2];
    wire d_read_address_valid = address_in_ram(d_r_memory_address);

    assign d_s_awready = !d_aw_pending_q && !d_bvalid_q;
    assign d_s_wready  = d_aw_pending_q && !d_r_valid_q && !d_bvalid_q;
    assign d_s_bid     = 1'b0;
    assign d_s_bresp   = d_bresp_q;
    assign d_s_bvalid  = d_bvalid_q;

    assign d_s_arready =
        !d_r_valid_q && !(d_aw_pending_q && d_s_wvalid);
    assign d_s_rid    = 1'b0;
    assign d_s_rdata  = d_rdata_q;
    assign d_s_rresp  = d_r_error_q ? AXI_SLVERR : AXI_OKAY;
    assign d_s_rlast  = (d_r_beats_left_q == 4'd0);
    assign d_s_rvalid = d_r_valid_q;

    m3_axi_ram_storage #(
        .FIRMWARE_HEX(FIRMWARE_HEX),
        .ADDRESS_WIDTH(RAM_ADDR_BITS - 2),
        .LOAD_FIRMWARE(LOAD_FIRMWARE)
    ) storage (
        .clk(clk),

        .i_read_en(i_accept || i_fetch_next),
        .i_read_valid(i_read_address_valid),
        .i_read_address(i_memory_index),
        .i_read_data(i_rdata_q),

        .d_read_en(d_mem_read_en),
        .d_read_valid(d_read_address_valid),
        .d_read_address(d_r_memory_index),
        .d_read_data(d_rdata_q),

        .d_write_en(d_w_fire),
        .d_write_valid(d_w_beat_valid),
        .d_write_address(d_w_memory_index),
        .d_write_data(d_s_wdata),
        .d_write_strb(d_s_wstrb)
    );

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            d_r_valid_q      <= 1'b0;
            d_r_error_q      <= 1'b0;
            d_r_address_q    <= 32'b0;
            d_r_beats_left_q <= 4'b0;
            d_aw_pending_q   <= 1'b0;
            d_w_error_q      <= 1'b0;
            d_w_address_q    <= 32'b0;
            d_w_beats_left_q <= 4'b0;
            d_bvalid_q       <= 1'b0;
            d_bresp_q        <= AXI_OKAY;
        end else begin
            if (d_r_accept) begin
                d_r_valid_q      <= 1'b1;
                d_r_error_q      <= !d_r_burst_valid;
                d_r_address_q    <= d_s_araddr;
                d_r_beats_left_q <= d_s_arlen;
            end else if (d_r_consume) begin
                if (d_r_beats_left_q == 4'd0) begin
                    d_r_valid_q <= 1'b0;
                end else begin
                    d_r_address_q    <= d_r_address_q + 32'd4;
                    d_r_beats_left_q <= d_r_beats_left_q - 4'd1;
                end
            end

            if (d_aw_accept) begin
                d_aw_pending_q   <= 1'b1;
                d_w_error_q      <= !d_w_burst_valid;
                d_w_address_q    <= d_s_awaddr;
                d_w_beats_left_q <= d_s_awlen;
            end else if (d_w_fire && !d_s_wlast) begin
                d_w_address_q    <= d_w_address_q + 32'd4;
                d_w_beats_left_q <= d_w_beats_left_q - 4'd1;
            end else if (d_w_fire && d_s_wlast) begin
                d_aw_pending_q <= 1'b0;
                d_bvalid_q     <= 1'b1;
                d_bresp_q      <= d_w_error_q ? AXI_SLVERR : AXI_OKAY;
            end

            if (d_s_bvalid && d_s_bready)
                d_bvalid_q <= 1'b0;
        end
    end
endmodule
