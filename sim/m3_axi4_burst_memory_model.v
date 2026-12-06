`timescale 1ns/1ps

// AXI4 INCR-burst memory model for directed tests.
//
// The model accepts one write and one read at a time. Test-control inputs must
// remain stable while a transaction is active. An injected write response
// error suppresses the memory update, making side-effect checks unambiguous.
// Read errors can be injected on one selected beat.
module m3_axi4_burst_memory_model #(
    parameter integer MEM_BYTES = 65536
) (
    input  wire        clk,
    input  wire        reset_n,

    input  wire [7:0]  cfg_aw_wait_cycles,
    input  wire [7:0]  cfg_w_wait_cycles,
    input  wire [7:0]  cfg_b_wait_cycles,
    input  wire [7:0]  cfg_ar_wait_cycles,
    input  wire [7:0]  cfg_r_wait_cycles,
    input  wire        cfg_write_error,
    input  wire        cfg_read_error,
    input  wire [3:0]  cfg_read_error_beat,

    input  wire [0:0]  s_awid,
    input  wire [31:0] s_awaddr,
    input  wire [3:0]  s_awlen,
    input  wire [2:0]  s_awsize,
    input  wire [1:0]  s_awburst,
    input  wire [2:0]  s_awprot,
    input  wire        s_awvalid,
    output wire        s_awready,
    input  wire [31:0] s_wdata,
    input  wire [3:0]  s_wstrb,
    input  wire        s_wlast,
    input  wire        s_wvalid,
    output wire        s_wready,
    output wire [0:0]  s_bid,
    output wire [1:0]  s_bresp,
    output wire        s_bvalid,
    input  wire        s_bready,

    input  wire [0:0]  s_arid,
    input  wire [31:0] s_araddr,
    input  wire [3:0]  s_arlen,
    input  wire [2:0]  s_arsize,
    input  wire [1:0]  s_arburst,
    input  wire [2:0]  s_arprot,
    input  wire        s_arvalid,
    output wire        s_arready,
    output wire [0:0]  s_rid,
    output wire [31:0] s_rdata,
    output wire [1:0]  s_rresp,
    output wire        s_rlast,
    output wire        s_rvalid,
    input  wire        s_rready
);
    localparam [1:0] AXI_OKAY   = 2'b00;
    localparam [1:0] AXI_SLVERR = 2'b10;

    reg [7:0] memory [0:MEM_BYTES-1];
    reg [31:0] write_data_q [0:15];
    reg [3:0]  write_strb_q [0:15];

    reg        aw_done_q;
    reg [31:0] aw_addr_q;
    reg [3:0]  aw_len_q;
    reg [7:0]  aw_wait_q;
    reg        aw_wait_started_q;

    reg        w_done_q;
    reg [3:0]  write_beat_q;
    reg [7:0]  w_wait_q;
    reg        w_wait_started_q;

    reg        b_pending_q;
    reg        bvalid_q;
    reg [1:0]  bresp_q;
    reg [7:0]  b_wait_q;

    reg        ar_done_q;
    reg [31:0] ar_addr_q;
    reg [3:0]  ar_len_q;
    reg [3:0]  read_beat_q;
    reg [7:0]  ar_wait_q;
    reg        ar_wait_started_q;
    reg [7:0]  r_wait_q;
    reg        rvalid_q;
    reg [31:0] rdata_q;
    reg [1:0]  rresp_q;
    reg        rlast_q;

    integer init_index;
    integer write_index;

    assign s_awready =
        !aw_done_q && !b_pending_q && !bvalid_q &&
        aw_wait_started_q && (aw_wait_q == 8'b0);
    assign s_wready =
        !w_done_q && !b_pending_q && !bvalid_q &&
        w_wait_started_q && (w_wait_q == 8'b0);
    assign s_bid   = 1'b0;
    assign s_bresp = bresp_q;
    assign s_bvalid = bvalid_q;

    assign s_arready =
        !ar_done_q && !rvalid_q &&
        ar_wait_started_q && (ar_wait_q == 8'b0);
    assign s_rid   = 1'b0;
    assign s_rdata = rdata_q;
    assign s_rresp = rresp_q;
    assign s_rlast = rlast_q;
    assign s_rvalid = rvalid_q;

    function [31:0] index_of;
        input [31:0] address;
        begin
            index_of = address & (MEM_BYTES - 1);
        end
    endfunction

    function [31:0] read_word;
        input [31:0] address;
        reg [31:0] aligned_address;
        begin
            aligned_address = address & 32'hFFFF_FFFC;
            read_word = {
                memory[index_of(aligned_address + 32'd3)],
                memory[index_of(aligned_address + 32'd2)],
                memory[index_of(aligned_address + 32'd1)],
                memory[index_of(aligned_address)]
            };
        end
    endfunction

    initial begin
        for (init_index = 0; init_index < MEM_BYTES;
             init_index = init_index + 1)
            memory[init_index] = 8'b0;
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            aw_done_q <= 1'b0;
            aw_addr_q <= 32'b0;
            aw_len_q <= 4'b0;
            aw_wait_q <= 8'b0;
            aw_wait_started_q <= 1'b0;
            w_done_q <= 1'b0;
            write_beat_q <= 4'b0;
            w_wait_q <= 8'b0;
            w_wait_started_q <= 1'b0;
            b_pending_q <= 1'b0;
            bvalid_q <= 1'b0;
            bresp_q <= AXI_OKAY;
            b_wait_q <= 8'b0;
            ar_done_q <= 1'b0;
            ar_addr_q <= 32'b0;
            ar_len_q <= 4'b0;
            read_beat_q <= 4'b0;
            ar_wait_q <= 8'b0;
            ar_wait_started_q <= 1'b0;
            r_wait_q <= 8'b0;
            rvalid_q <= 1'b0;
            rdata_q <= 32'b0;
            rresp_q <= AXI_OKAY;
            rlast_q <= 1'b0;
        end else begin
            // AW may complete before or after W. Its payload remains stable
            // until the write response is accepted.
            if (s_awvalid && !aw_done_q) begin
                if (!aw_wait_started_q) begin
                    aw_wait_started_q <= 1'b1;
                    aw_wait_q <= cfg_aw_wait_cycles;
                end else if (aw_wait_q != 8'b0) begin
                    aw_wait_q <= aw_wait_q - 1'b1;
                end else begin
                    aw_done_q <= 1'b1;
                    aw_addr_q <= s_awaddr;
                    aw_len_q <= s_awlen;
                end
            end

            if (s_wvalid && !w_done_q) begin
                if (!w_wait_started_q) begin
                    w_wait_started_q <= 1'b1;
                    w_wait_q <= cfg_w_wait_cycles;
                end else if (w_wait_q != 8'b0) begin
                    w_wait_q <= w_wait_q - 1'b1;
                end else if (s_wvalid && s_wready) begin
                    write_data_q[write_beat_q] <= s_wdata;
                    write_strb_q[write_beat_q] <= s_wstrb;
                    w_wait_started_q <= 1'b0;
                    if (s_wlast)
                        w_done_q <= 1'b1;
                    else
                        write_beat_q <= write_beat_q + 1'b1;
                end
            end

            // Commit exactly once after AW and the complete W burst. The
            // error-injected case intentionally produces no memory side effect.
            if (aw_done_q && w_done_q &&
                !b_pending_q && !bvalid_q) begin
                if (cfg_write_error) begin
                    bresp_q <= AXI_SLVERR;
                end else begin
                    for (write_index = 0; write_index < 16;
                         write_index = write_index + 1) begin
                        if (write_index <= aw_len_q) begin
                            if (write_strb_q[write_index][0])
                                memory[index_of(
                                    aw_addr_q +
                                    (write_index * 32'd4))] <=
                                    write_data_q[write_index][7:0];
                            if (write_strb_q[write_index][1])
                                memory[index_of(
                                    aw_addr_q +
                                    (write_index * 32'd4) + 32'd1)] <=
                                    write_data_q[write_index][15:8];
                            if (write_strb_q[write_index][2])
                                memory[index_of(
                                    aw_addr_q +
                                    (write_index * 32'd4) + 32'd2)] <=
                                    write_data_q[write_index][23:16];
                            if (write_strb_q[write_index][3])
                                memory[index_of(
                                    aw_addr_q +
                                    (write_index * 32'd4) + 32'd3)] <=
                                    write_data_q[write_index][31:24];
                        end
                    end
                    bresp_q <= AXI_OKAY;
                end
                b_pending_q <= 1'b1;
                b_wait_q <= cfg_b_wait_cycles;
            end else if (b_pending_q) begin
                if (b_wait_q != 8'b0) begin
                    b_wait_q <= b_wait_q - 1'b1;
                end else begin
                    b_pending_q <= 1'b0;
                    bvalid_q <= 1'b1;
                end
            end else if (bvalid_q && s_bready) begin
                bvalid_q <= 1'b0;
                aw_done_q <= 1'b0;
                w_done_q <= 1'b0;
                write_beat_q <= 4'b0;
                aw_wait_started_q <= 1'b0;
                w_wait_started_q <= 1'b0;
            end

            // AR starts each read transaction. One R beat is produced for each
            // AXI data beat, with the configured response delay between beats.
            if (s_arvalid && !ar_done_q) begin
                if (!ar_wait_started_q) begin
                    ar_wait_started_q <= 1'b1;
                    ar_wait_q <= cfg_ar_wait_cycles;
                end else if (ar_wait_q != 8'b0) begin
                    ar_wait_q <= ar_wait_q - 1'b1;
                end else begin
                    ar_done_q <= 1'b1;
                    ar_addr_q <= s_araddr;
                    ar_len_q <= s_arlen;
                    read_beat_q <= 4'b0;
                    r_wait_q <= cfg_r_wait_cycles;
                end
            end

            if (ar_done_q && !rvalid_q) begin
                if (r_wait_q != 8'b0) begin
                    r_wait_q <= r_wait_q - 1'b1;
                end else begin
                    rdata_q <= read_word(
                        ar_addr_q + (read_beat_q * 32'd4));
                    rresp_q <=
                        (cfg_read_error &&
                         (read_beat_q == cfg_read_error_beat)) ?
                        AXI_SLVERR : AXI_OKAY;
                    rlast_q <= (read_beat_q == ar_len_q);
                    rvalid_q <= 1'b1;
                end
            end else if (rvalid_q && s_rready) begin
                rvalid_q <= 1'b0;
                if (rlast_q) begin
                    ar_done_q <= 1'b0;
                    ar_wait_started_q <= 1'b0;
                    read_beat_q <= 4'b0;
                end else begin
                    read_beat_q <= read_beat_q + 1'b1;
                    r_wait_q <= cfg_r_wait_cycles;
                end
            end
        end
    end
endmodule
