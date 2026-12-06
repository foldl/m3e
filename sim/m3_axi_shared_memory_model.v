`timescale 1ns/1ps

// Two-port AXI4-Lite memory used by the self-modifying-code SoC test.
//
// The instruction and data masters have independent AXI4-Lite ports, but both
// ports address the same byte array. This models the normal interconnect-level
// point of unification: an instruction refetch after a data write must observe
// the new bytes.
//
// Each port supports one outstanding read or one outstanding write. The
// instruction port is read-only in this model.
module m3_axi_shared_memory_model #(
    parameter integer MEM_BYTES = 65536,
    parameter integer WAIT_CYCLES = 1
) (
    input  wire        clk,
    input  wire        reset_n,

    // Instruction-side AXI4-Lite slave.
    input  wire [31:0] i_s_awaddr,
    input  wire [2:0]  i_s_awprot,
    input  wire        i_s_awvalid,
    output wire        i_s_awready,
    input  wire [31:0] i_s_wdata,
    input  wire [3:0]  i_s_wstrb,
    input  wire        i_s_wvalid,
    output wire        i_s_wready,
    output wire [1:0]  i_s_bresp,
    output wire        i_s_bvalid,
    input  wire        i_s_bready,
    input  wire [31:0] i_s_araddr,
    input  wire [2:0]  i_s_arprot,
    input  wire        i_s_arvalid,
    output wire        i_s_arready,
    output wire [31:0] i_s_rdata,
    output wire [1:0]  i_s_rresp,
    output wire        i_s_rvalid,
    input  wire        i_s_rready,

    // Data-side AXI4-Lite slave.
    input  wire [31:0] d_s_awaddr,
    input  wire [2:0]  d_s_awprot,
    input  wire        d_s_awvalid,
    output wire        d_s_awready,
    input  wire [31:0] d_s_wdata,
    input  wire [3:0]  d_s_wstrb,
    input  wire        d_s_wvalid,
    output wire        d_s_wready,
    output wire [1:0]  d_s_bresp,
    output wire        d_s_bvalid,
    input  wire        d_s_bready,
    input  wire [31:0] d_s_araddr,
    input  wire [2:0]  d_s_arprot,
    input  wire        d_s_arvalid,
    output wire        d_s_arready,
    output wire [31:0] d_s_rdata,
    output wire [1:0]  d_s_rresp,
    output wire        d_s_rvalid,
    input  wire        d_s_rready
);
    reg [7:0] memory [0:MEM_BYTES-1];
    reg [8*260-1:0] init_file_name;
    integer init_index;

    // Instruction port state.
    reg        i_ar_done_q;
    reg [31:0] i_ar_addr_q;
    reg        i_rvalid_q;
    reg [31:0] i_rdata_q;
    reg [31:0] i_read_wait_q;

    // Data port state.
    reg        d_aw_done_q;
    reg        d_w_done_q;
    reg [31:0] d_aw_addr_q;
    reg [31:0] d_w_data_q;
    reg [3:0]  d_w_strb_q;
    reg        d_bvalid_q;
    reg [31:0] d_write_wait_q;

    reg        d_ar_done_q;
    reg [31:0] d_ar_addr_q;
    reg        d_rvalid_q;
    reg [31:0] d_rdata_q;
    reg [31:0] d_read_wait_q;

    assign i_s_awready = 1'b0;
    assign i_s_wready  = 1'b0;
    assign i_s_bresp   = 2'b00;
    assign i_s_bvalid  = 1'b0;
    assign i_s_arready = !i_ar_done_q && !i_rvalid_q;
    assign i_s_rdata   = i_rdata_q;
    assign i_s_rresp   = 2'b00;
    assign i_s_rvalid  = i_rvalid_q;

    assign d_s_awready = !d_aw_done_q && !d_bvalid_q;
    assign d_s_wready  = !d_w_done_q && !d_bvalid_q;
    assign d_s_bresp   = 2'b00;
    assign d_s_bvalid  = d_bvalid_q;
    assign d_s_arready = !d_ar_done_q && !d_rvalid_q;
    assign d_s_rdata   = d_rdata_q;
    assign d_s_rresp   = 2'b00;
    assign d_s_rvalid  = d_rvalid_q;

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

    // Load byte-per-line hex images without warning when the image is smaller
    // than the backing simulation memory.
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

    initial begin
        for (init_index = 0; init_index < MEM_BYTES;
             init_index = init_index + 1)
            memory[init_index] = 8'b0;
        if ($value$plusargs("MEMFILE=%s", init_file_name))
            load_hex_file(init_file_name);
    end

    // Instruction reads.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            i_ar_done_q   <= 1'b0;
            i_ar_addr_q   <= 32'b0;
            i_rvalid_q    <= 1'b0;
            i_rdata_q     <= 32'b0;
            i_read_wait_q <= 32'b0;
        end else begin
            if (i_s_arvalid && i_s_arready) begin
                i_ar_done_q   <= 1'b1;
                i_ar_addr_q   <= i_s_araddr;
                i_read_wait_q <= WAIT_CYCLES;
            end else if (i_ar_done_q && !i_rvalid_q) begin
                if (i_read_wait_q == 0) begin
                    i_rdata_q   <= read_word(i_ar_addr_q);
                    i_rvalid_q  <= 1'b1;
                    i_ar_done_q <= 1'b0;
                end else begin
                    i_read_wait_q <= i_read_wait_q - 1;
                end
            end else if (i_rvalid_q && i_s_rready) begin
                i_rvalid_q <= 1'b0;
            end
        end
    end

    // Data writes. The shared array is updated only after both AW and W have
    // arrived, just like the single-port AXI memory model.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            d_aw_done_q  <= 1'b0;
            d_w_done_q   <= 1'b0;
            d_aw_addr_q  <= 32'b0;
            d_w_data_q   <= 32'b0;
            d_w_strb_q   <= 4'b0;
            d_bvalid_q   <= 1'b0;
            d_write_wait_q <= 32'b0;
        end else begin
            if (d_s_awvalid && d_s_awready) begin
                d_aw_done_q <= 1'b1;
                d_aw_addr_q <= d_s_awaddr;
            end
            if (d_s_wvalid && d_s_wready) begin
                d_w_done_q <= 1'b1;
                d_w_data_q <= d_s_wdata;
                d_w_strb_q <= d_s_wstrb;
            end

            if (d_aw_done_q && d_w_done_q && !d_bvalid_q &&
                (d_write_wait_q == 0)) begin
                if (d_w_strb_q[0])
                    memory[index_of(d_aw_addr_q)] <= d_w_data_q[7:0];
                if (d_w_strb_q[1])
                    memory[index_of(d_aw_addr_q + 1)] <= d_w_data_q[15:8];
                if (d_w_strb_q[2])
                    memory[index_of(d_aw_addr_q + 2)] <= d_w_data_q[23:16];
                if (d_w_strb_q[3])
                    memory[index_of(d_aw_addr_q + 3)] <= d_w_data_q[31:24];
                d_aw_done_q <= 1'b0;
                d_w_done_q  <= 1'b0;
                d_bvalid_q  <= 1'b1;
            end else if (d_aw_done_q && d_w_done_q && !d_bvalid_q) begin
                d_write_wait_q <= d_write_wait_q - 1;
            end else if (d_bvalid_q && d_s_bready) begin
                d_bvalid_q <= 1'b0;
            end
        end
    end

    // Data reads.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            d_ar_done_q   <= 1'b0;
            d_ar_addr_q   <= 32'b0;
            d_rvalid_q    <= 1'b0;
            d_rdata_q     <= 32'b0;
            d_read_wait_q <= 32'b0;
        end else begin
            if (d_s_arvalid && d_s_arready) begin
                d_ar_done_q   <= 1'b1;
                d_ar_addr_q   <= d_s_araddr;
                d_read_wait_q <= WAIT_CYCLES;
            end else if (d_ar_done_q && !d_rvalid_q) begin
                if (d_read_wait_q == 0) begin
                    d_rdata_q   <= read_word(d_ar_addr_q);
                    d_rvalid_q  <= 1'b1;
                    d_ar_done_q <= 1'b0;
                end else begin
                    d_read_wait_q <= d_read_wait_q - 1;
                end
            end else if (d_rvalid_q && d_s_rready) begin
                d_rvalid_q <= 1'b0;
            end
        end
    end
endmodule
