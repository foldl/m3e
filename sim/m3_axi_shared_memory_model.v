`timescale 1ns/1ps

// Two-port full-AXI4 INCR-burst memory used by SoC integration tests.
//
// Instruction and data ports share one byte array, modelling the point of
// unification for self-modifying-code tests. Each port accepts one transaction
// at a time. The instruction port is read-only. AW and W may complete in either
// order; write data is committed once, after the complete W burst and AW are
// both present.
//
// The model checks the educational burst subset used by the SoC:
// - ID zero, 4-byte AxSIZE, INCR, at most four beats;
// - word-aligned start and no 4 KiB boundary crossing;
// - WLAST/RLAST exactly on the final beat.
// Optional error inputs inject a per-beat read error or whole-write error.
module m3_axi_shared_memory_model #(
    parameter integer MEM_BYTES = 65536,
    parameter integer WAIT_CYCLES = 1,
    parameter MEMFILE = ""
) (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        cfg_i_read_error,
    input  wire [3:0]  cfg_i_read_error_beat,
    input  wire        cfg_d_write_error,
    input  wire        cfg_d_read_error,
    input  wire [3:0]  cfg_d_read_error_beat,

    // Instruction-side AXI4 slave.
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

    // Data-side AXI4 slave.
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
    localparam [2:0] AXI_SIZE4  = 3'b010;
    localparam [1:0] AXI_INCR   = 2'b01;

    reg [7:0] memory [0:MEM_BYTES-1];
    reg [8*260-1:0] init_file_name;
    integer init_index;

    reg        i_ar_done_q;
    reg [31:0] i_ar_addr_q;
    reg [3:0]  i_ar_len_q;
    reg [3:0]  i_read_beat_q;
    reg [31:0] i_wait_q;
    reg        i_rvalid_q;
    reg [31:0] i_rdata_q;
    reg [1:0]  i_rresp_q;
    reg        i_rlast_q;
    reg        i_ar_bad_q;

    reg        d_aw_done_q;
    reg        d_w_done_q;
    reg [31:0] d_aw_addr_q;
    reg [3:0]  d_aw_len_q;
    reg        d_aw_bad_q;
    reg [4:0]  d_w_count_q;
    reg [4:0]  d_w_last_count_q;
    reg [4:0]  d_w_last_index_q;
    reg [31:0] d_write_data_q [0:15];
    reg [3:0]  d_write_strb_q [0:15];
    reg        d_bvalid_q;
    reg [1:0]  d_bresp_q;

    reg        d_ar_done_q;
    reg [31:0] d_ar_addr_q;
    reg [3:0]  d_ar_len_q;
    reg [3:0]  d_read_beat_q;
    reg [31:0] d_wait_q;
    reg        d_rvalid_q;
    reg [31:0] d_rdata_q;
    reg [1:0]  d_rresp_q;
    reg        d_rlast_q;
    reg        d_ar_bad_q;

    integer write_index;
    integer byte_index;

    function [31:0] index_of;
        input [31:0] address;
        begin
            index_of = address & (MEM_BYTES - 1);
        end
    endfunction

    function [31:0] read_word;
        input [31:0] address;
        reg [31:0] base;
        begin
            base = address & 32'hFFFF_FFFC;
            read_word = {
                memory[index_of(base + 32'd3)],
                memory[index_of(base + 32'd2)],
                memory[index_of(base + 32'd1)],
                memory[index_of(base)]
            };
        end
    endfunction

    function burst_attributes_legal;
        input [31:0] address;
        input [3:0]  length;
        input [2:0]  size;
        input [1:0]  kind;
        input [0:0]  id;
        reg [31:0] burst_bytes;
        begin
            burst_bytes = ({28'b0, length} + 32'd1) * 32'd4;
            burst_attributes_legal =
                (id == 1'b0) &&
                (address[1:0] == 2'b00) &&
                (size == AXI_SIZE4) &&
                (kind == AXI_INCR) &&
                (length <= 4'd3) &&
                (({20'b0, address[11:0]} + burst_bytes) <= 32'd4096);
        end
    endfunction

    // The instruction port is read-only.
    assign i_s_awready = 1'b0;
    assign i_s_wready  = 1'b0;
    assign i_s_bid     = 1'b0;
    assign i_s_bresp   = AXI_OKAY;
    assign i_s_bvalid  = 1'b0;

    assign i_s_arready = !i_ar_done_q && !i_rvalid_q;
    assign i_s_rid     = 1'b0;
    assign i_s_rdata   = i_rdata_q;
    assign i_s_rresp   = i_rresp_q;
    assign i_s_rlast   = i_rlast_q;
    assign i_s_rvalid  = i_rvalid_q;

    assign d_s_awready = !d_aw_done_q && !d_bvalid_q;
    assign d_s_wready  = !d_w_done_q && !d_bvalid_q;
    assign d_s_bid     = 1'b0;
    assign d_s_bresp   = d_bresp_q;
    assign d_s_bvalid  = d_bvalid_q;
    assign d_s_arready = !d_ar_done_q && !d_rvalid_q;
    assign d_s_rid     = 1'b0;
    assign d_s_rdata   = d_rdata_q;
    assign d_s_rresp   = d_rresp_q;
    assign d_s_rlast   = d_rlast_q;
    assign d_s_rvalid  = d_rvalid_q;

    task load_hex_file;
        input [8*260-1:0] file_name;
        integer file_handle;
        integer characters_read;
        integer scan_status;
        integer load_index;
        reg [8*32-1:0] line;
        reg [31:0] address_value;
        reg [31:0] byte_value;
        begin
            file_handle = $fopen(file_name, "r");
            if (file_handle == 0) begin
                $display("ERROR: cannot open memory image %0s", file_name);
            end else begin
                load_index = 0;
                while (!$feof(file_handle)) begin
                    line = 0;
                    characters_read = $fgets(line, file_handle);
                    if (characters_read > 0) begin
                        scan_status = $sscanf(line, "@%h", address_value);
                        if (scan_status == 1) begin
                            load_index = address_value &
                                         (MEM_BYTES - 1);
                        end else begin
                            scan_status = $sscanf(line, "%h", byte_value);
                            if ((scan_status == 1) &&
                                (load_index < MEM_BYTES)) begin
                                memory[load_index] = byte_value[7:0];
                                load_index = load_index + 1;
                            end
                        end
                    end
                end
                $fclose(file_handle);
            end
        end
    endtask

    task write_byte_sim;
        input integer address;
        input [7:0] data;
        begin
            memory[address & (MEM_BYTES - 1)] = data;
        end
    endtask

    initial begin
        for (init_index = 0; init_index < MEM_BYTES;
             init_index = init_index + 1)
            memory[init_index] = 8'b0;
        if (MEMFILE != "")
            load_hex_file(MEMFILE);
        else if ($value$plusargs("MEMFILE=%s", init_file_name))
            load_hex_file(init_file_name);
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            i_ar_done_q   <= 1'b0;
            i_ar_addr_q   <= 32'b0;
            i_ar_len_q    <= 4'b0;
            i_read_beat_q <= 4'b0;
            i_wait_q      <= WAIT_CYCLES;
            i_rvalid_q    <= 1'b0;
            i_rdata_q     <= 32'b0;
            i_rresp_q     <= AXI_OKAY;
            i_rlast_q     <= 1'b0;
            i_ar_bad_q    <= 1'b0;
        end else begin
            if (i_s_arvalid && i_s_arready) begin
                i_ar_done_q   <= 1'b1;
                i_ar_addr_q   <= i_s_araddr;
                i_ar_len_q    <= i_s_arlen;
                i_read_beat_q <= 4'b0;
                i_wait_q      <= WAIT_CYCLES;
                i_ar_bad_q    <= !burst_attributes_legal(
                    i_s_araddr, i_s_arlen, i_s_arsize,
                    i_s_arburst, i_s_arid);
                if ((i_s_arid != 1'b0) ||
                    !burst_attributes_legal(
                        i_s_araddr, i_s_arlen, i_s_arsize,
                        i_s_arburst, i_s_arid))
                    $display("FAIL: instruction AXI AR burst boundary/attributes");
            end else if (i_ar_done_q && !i_rvalid_q) begin
                if (i_wait_q == 32'd0) begin
                    i_rdata_q <= read_word(
                        i_ar_addr_q + ({28'b0, i_read_beat_q} * 32'd4));
                    i_rresp_q <=
                        (i_ar_bad_q ||
                         (cfg_i_read_error &&
                          (i_read_beat_q == cfg_i_read_error_beat))) ?
                        AXI_SLVERR : AXI_OKAY;
                    i_rlast_q <= (i_read_beat_q == i_ar_len_q);
                    i_rvalid_q <= 1'b1;
                end else begin
                    i_wait_q <= i_wait_q - 32'd1;
                end
            end else if (i_rvalid_q && i_s_rready) begin
                i_rvalid_q <= 1'b0;
                if (i_rlast_q) begin
                    i_ar_done_q <= 1'b0;
                    i_ar_bad_q  <= 1'b0;
                end else begin
                    i_read_beat_q <= i_read_beat_q + 4'd1;
                    i_wait_q <= WAIT_CYCLES;
                end
            end
        end
    end

    // Data write channel. AW and W readiness are independent, and the write
    // is committed once after both channels and their final beat are complete.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            d_aw_done_q       <= 1'b0;
            d_w_done_q        <= 1'b0;
            d_aw_addr_q       <= 32'b0;
            d_aw_len_q        <= 4'b0;
            d_aw_bad_q        <= 1'b0;
            d_w_count_q       <= 5'b0;
            d_w_last_count_q  <= 5'b0;
            d_w_last_index_q  <= 5'b0;
            d_bvalid_q        <= 1'b0;
            d_bresp_q         <= AXI_OKAY;
            for (write_index = 0; write_index < 16;
                 write_index = write_index + 1) begin
                d_write_data_q[write_index] <= 32'b0;
                d_write_strb_q[write_index] <= 4'b0;
            end
        end else begin
            if (d_s_awvalid && d_s_awready) begin
                d_aw_done_q <= 1'b1;
                d_aw_addr_q <= d_s_awaddr;
                d_aw_len_q  <= d_s_awlen;
                d_aw_bad_q  <= !burst_attributes_legal(
                    d_s_awaddr, d_s_awlen, d_s_awsize,
                    d_s_awburst, d_s_awid);
                if ((d_s_awid != 1'b0) ||
                    !burst_attributes_legal(
                        d_s_awaddr, d_s_awlen, d_s_awsize,
                        d_s_awburst, d_s_awid))
                    $display("FAIL: data AXI AW burst boundary/attributes");
            end

            if (d_s_wvalid && d_s_wready) begin
                if (d_w_count_q < 5'd16) begin
                    d_write_data_q[d_w_count_q] <= d_s_wdata;
                    d_write_strb_q[d_w_count_q] <= d_s_wstrb;
                end
                d_w_count_q <= d_w_count_q + 5'd1;
                if (d_s_wlast) begin
                    d_w_last_count_q <= d_w_last_count_q + 5'd1;
                    d_w_last_index_q <= d_w_count_q;
                    d_w_done_q       <= 1'b1;
                end
            end

            if (d_aw_done_q && d_w_done_q && !d_bvalid_q) begin
                if (!d_aw_bad_q && !cfg_d_write_error &&
                    (d_w_count_q ==
                     ({1'b0, d_aw_len_q} + 5'd1)) &&
                    (d_w_last_count_q == 5'd1) &&
                    (d_w_last_index_q == d_aw_len_q)) begin
                    for (write_index = 0; write_index < 16;
                         write_index = write_index + 1) begin
                        if (write_index <= d_aw_len_q) begin
                            if (d_write_strb_q[write_index][0])
                                memory[index_of(
                                    d_aw_addr_q +
                                    (write_index * 32'd4))] <=
                                    d_write_data_q[write_index][7:0];
                            if (d_write_strb_q[write_index][1])
                                memory[index_of(
                                    d_aw_addr_q +
                                    (write_index * 32'd4) + 32'd1)] <=
                                    d_write_data_q[write_index][15:8];
                            if (d_write_strb_q[write_index][2])
                                memory[index_of(
                                    d_aw_addr_q +
                                    (write_index * 32'd4) + 32'd2)] <=
                                    d_write_data_q[write_index][23:16];
                            if (d_write_strb_q[write_index][3])
                                memory[index_of(
                                    d_aw_addr_q +
                                    (write_index * 32'd4) + 32'd3)] <=
                                    d_write_data_q[write_index][31:24];
                        end
                    end
                    d_bresp_q <= AXI_OKAY;
                end else begin
                    d_bresp_q <= AXI_SLVERR;
                end
                d_bvalid_q       <= 1'b1;
                d_aw_done_q      <= 1'b0;
                d_w_done_q       <= 1'b0;
                d_w_count_q      <= 5'b0;
                d_w_last_count_q <= 5'b0;
                d_w_last_index_q <= 5'b0;
            end else if (d_bvalid_q && d_s_bready) begin
                d_bvalid_q <= 1'b0;
                d_aw_bad_q <= 1'b0;
            end
        end
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            d_ar_done_q   <= 1'b0;
            d_ar_addr_q   <= 32'b0;
            d_ar_len_q    <= 4'b0;
            d_read_beat_q <= 4'b0;
            d_wait_q      <= WAIT_CYCLES;
            d_rvalid_q    <= 1'b0;
            d_rdata_q     <= 32'b0;
            d_rresp_q     <= AXI_OKAY;
            d_rlast_q     <= 1'b0;
            d_ar_bad_q    <= 1'b0;
        end else begin
            if (d_s_arvalid && d_s_arready) begin
                d_ar_done_q   <= 1'b1;
                d_ar_addr_q   <= d_s_araddr;
                d_ar_len_q    <= d_s_arlen;
                d_read_beat_q <= 4'b0;
                d_wait_q      <= WAIT_CYCLES;
                d_ar_bad_q    <= !burst_attributes_legal(
                    d_s_araddr, d_s_arlen, d_s_arsize,
                    d_s_arburst, d_s_arid);
                if ((d_s_arid != 1'b0) ||
                    !burst_attributes_legal(
                        d_s_araddr, d_s_arlen, d_s_arsize,
                        d_s_arburst, d_s_arid))
                    $display("FAIL: data AXI AR burst boundary/attributes");
            end else if (d_ar_done_q && !d_rvalid_q) begin
                if (d_wait_q == 32'd0) begin
                    d_rdata_q <= read_word(
                        d_ar_addr_q + ({28'b0, d_read_beat_q} * 32'd4));
                    d_rresp_q <=
                        (d_ar_bad_q ||
                         (cfg_d_read_error &&
                          (d_read_beat_q == cfg_d_read_error_beat))) ?
                        AXI_SLVERR : AXI_OKAY;
                    d_rlast_q <= (d_read_beat_q == d_ar_len_q);
                    d_rvalid_q <= 1'b1;
                end else begin
                    d_wait_q <= d_wait_q - 32'd1;
                end
            end else if (d_rvalid_q && d_s_rready) begin
                d_rvalid_q <= 1'b0;
                if (d_rlast_q) begin
                    d_ar_done_q <= 1'b0;
                    d_ar_bad_q  <= 1'b0;
                end else begin
                    d_read_beat_q <= d_read_beat_q + 4'd1;
                    d_wait_q <= WAIT_CYCLES;
                end
            end
        end
    end
endmodule
