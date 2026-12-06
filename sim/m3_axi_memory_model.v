`timescale 1ns/1ps

// Small AXI4-Lite slave used by the SoC integration tests. It supports one
// outstanding read and one outstanding write and a byte-oriented memory image.
module m3_axi_memory_model #(
    parameter integer MEM_BYTES = 65536,
    parameter integer WAIT_CYCLES = 1
) (
    input  wire        clk,
    input  wire        reset_n,

    input  wire [31:0] s_awaddr,
    input  wire [2:0]  s_awprot,
    input  wire        s_awvalid,
    output wire        s_awready,
    input  wire [31:0] s_wdata,
    input  wire [3:0]  s_wstrb,
    input  wire        s_wvalid,
    output wire        s_wready,
    output wire [1:0]  s_bresp,
    output wire        s_bvalid,
    input  wire        s_bready,

    input  wire [31:0] s_araddr,
    input  wire [2:0]  s_arprot,
    input  wire        s_arvalid,
    output wire        s_arready,
    output wire [31:0] s_rdata,
    output wire [1:0]  s_rresp,
    output wire        s_rvalid,
    input  wire        s_rready
);
    reg [7:0] memory [0:MEM_BYTES-1];
    reg [8*260-1:0] init_file_name;
    integer init_index;

    reg        aw_done_q;
    reg        w_done_q;
    reg [31:0] aw_addr_q;
    reg [31:0] w_data_q;
    reg [3:0]  w_strb_q;
    reg        bvalid_q;
    reg        write_pending_q;
    reg [31:0] write_wait_q;

    reg        ar_done_q;
    reg [31:0] ar_addr_q;
    reg        rvalid_q;
    reg [31:0] rdata_q;
    reg [31:0] read_wait_q;

    assign s_awready = !aw_done_q && !bvalid_q;
    assign s_wready  = !w_done_q && !bvalid_q;
    assign s_bresp   = 2'b00;
    assign s_bvalid  = bvalid_q;
    assign s_arready = !ar_done_q && !rvalid_q;
    assign s_rdata   = rdata_q;
    assign s_rresp   = 2'b00;
    assign s_rvalid  = rvalid_q;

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

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            aw_done_q <= 1'b0;
            w_done_q <= 1'b0;
            aw_addr_q <= 32'b0;
            w_data_q <= 32'b0;
            w_strb_q <= 4'b0;
            bvalid_q <= 1'b0;
            write_pending_q <= 1'b0;
            write_wait_q <= 32'b0;
            ar_done_q <= 1'b0;
            ar_addr_q <= 32'b0;
            rvalid_q <= 1'b0;
            rdata_q <= 32'b0;
            read_wait_q <= 32'b0;
        end else begin
            if (s_awvalid && s_awready) begin
                aw_done_q <= 1'b1;
                aw_addr_q <= s_awaddr;
            end
            if (s_wvalid && s_wready) begin
                w_done_q <= 1'b1;
                w_data_q <= s_wdata;
                w_strb_q <= s_wstrb;
            end

            if (aw_done_q && w_done_q && !bvalid_q &&
                !write_pending_q) begin
                if (w_strb_q[0])
                    memory[index_of(aw_addr_q)] <= w_data_q[7:0];
                if (w_strb_q[1])
                    memory[index_of(aw_addr_q + 1)] <= w_data_q[15:8];
                if (w_strb_q[2])
                    memory[index_of(aw_addr_q + 2)] <= w_data_q[23:16];
                if (w_strb_q[3])
                    memory[index_of(aw_addr_q + 3)] <= w_data_q[31:24];
                aw_done_q <= 1'b0;
                w_done_q <= 1'b0;
                write_pending_q <= 1'b0;
                bvalid_q <= 1'b1;
            end else if (bvalid_q && s_bready) begin
                bvalid_q <= 1'b0;
            end

            if (s_arvalid && s_arready) begin
                ar_done_q <= 1'b1;
                ar_addr_q <= s_araddr;
                read_wait_q <= WAIT_CYCLES;
            end else if (ar_done_q && !rvalid_q) begin
                if (read_wait_q == 0) begin
                    rdata_q <= read_word(ar_addr_q);
                    rvalid_q <= 1'b1;
                    ar_done_q <= 1'b0;
                end else begin
                    read_wait_q <= read_wait_q - 1;
                end
            end else if (rvalid_q && s_rready) begin
                rvalid_q <= 1'b0;
            end
        end
    end
endmodule

