`timescale 1ns / 1ps

// Byte-addressable simulation memory for the M3E-1 ready/valid bus.
//
// Both ports return the naturally aligned 32-bit little-endian word that
// contains the requested address. A data write uses data_wstrb relative to
// data_addr, so subword stores never modify neighboring bytes.
module m3_memory_model #(
    parameter [31:0] MEM_BYTES         = 32'd65536,
    parameter [31:0] INSTR_WAIT_CYCLES = 32'd0,
    parameter [31:0] DATA_WAIT_CYCLES  = 32'd0,
    parameter [31:0] FAULT_ADDR        = 32'hffff_ffff,
    parameter        INIT_FILE         = ""
) (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        instr_req,
    input  wire [31:0] instr_addr,
    output reg  [31:0] instr_rdata,
    output reg         instr_ready,
    output reg         instr_error,

    input  wire        data_req,
    input  wire        data_we,
    input  wire [31:0] data_addr,
    input  wire [31:0] data_wdata,
    input  wire [3:0]  data_wstrb,
    output reg  [31:0] data_rdata,
    output reg         data_ready,
    output reg         data_error,

    input  wire        inject_instr_error,
    input  wire        inject_data_error
);

    reg [7:0] memory [0:MEM_BYTES-1];
    reg [31:0] instr_wait_count_q;
    reg [31:0] data_wait_count_q;
    integer init_index;
    reg [8*260-1:0] init_file_name;

    // Memory byte indices wrap within MEM_BYTES. The default 64 KiB size keeps
    // a small smoke program readable while retaining normal 32-bit addresses.
    function [31:0] byte_index;
        input [31:0] address;
        begin
            byte_index = address & (MEM_BYTES - 32'd1);
        end
    endfunction

    function [31:0] aligned_word;
        input [31:0] address;
        reg [31:0] base;
        begin
            base = {address[31:2], 2'b00};
            aligned_word = {
                memory[byte_index(base + 32'd3)],
                memory[byte_index(base + 32'd2)],
                memory[byte_index(base + 32'd1)],
                memory[byte_index(base)]
            };
        end
    endfunction

    initial begin
        for (init_index = 0; init_index < MEM_BYTES;
             init_index = init_index + 1) begin
            memory[init_index] = 8'h00;
        end

        // An explicit parameter is useful in a self-contained testbench.
        // The plusarg allows a script to select a program without recompiling.
        if (INIT_FILE != "") begin
            $readmemh(INIT_FILE, memory);
        end
        if ($value$plusargs("MEMFILE=%s", init_file_name)) begin
            $readmemh(init_file_name, memory);
        end
    end

    // Instruction port handshake. The requester must hold its request stable
    // until ready or error, as specified by docs/ARCHITECTURE.md.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            instr_rdata     <= 32'h0000_0000;
            instr_ready     <= 1'b0;
            instr_error     <= 1'b0;
            instr_wait_count_q <= 32'd0;
        end else if (!instr_req) begin
            instr_ready     <= 1'b0;
            instr_error     <= 1'b0;
            instr_wait_count_q <= 32'd0;
        end else if (!instr_ready && !instr_error) begin
            if (instr_wait_count_q >= INSTR_WAIT_CYCLES) begin
                instr_rdata <= aligned_word(instr_addr);
                instr_wait_count_q <= 32'd0;
                if (inject_instr_error || (instr_addr == FAULT_ADDR)) begin
                    instr_error <= 1'b1;
                    instr_ready <= 1'b0;
                end else begin
                    instr_ready <= 1'b1;
                    instr_error <= 1'b0;
                end
            end else begin
                instr_wait_count_q <= instr_wait_count_q + 32'd1;
            end
        end else begin
            // A completed transaction is visible for one cycle. If the core
            // leaves req asserted, the following cycle starts a fresh request.
            instr_ready <= 1'b0;
            instr_error <= 1'b0;
            instr_wait_count_q <= 32'd0;
        end
    end

    // Data port handshake and byte-lane writes.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            data_rdata      <= 32'h0000_0000;
            data_ready      <= 1'b0;
            data_error      <= 1'b0;
            data_wait_count_q <= 32'd0;
        end else if (!data_req) begin
            data_ready      <= 1'b0;
            data_error      <= 1'b0;
            data_wait_count_q <= 32'd0;
        end else if (!data_ready && !data_error) begin
            if (data_wait_count_q >= DATA_WAIT_CYCLES) begin
                data_rdata <= aligned_word(data_addr);
                data_wait_count_q <= 32'd0;
                if (inject_data_error || (data_addr == FAULT_ADDR)) begin
                    data_error <= 1'b1;
                    data_ready <= 1'b0;
                end else begin
                    data_ready <= 1'b1;
                    data_error <= 1'b0;
                    if (data_we) begin
                        if (data_wstrb[0]) begin
                            memory[byte_index(data_addr)] <= data_wdata[7:0];
                        end
                        if (data_wstrb[1]) begin
                            memory[byte_index(data_addr + 32'd1)] <=
                                data_wdata[15:8];
                        end
                        if (data_wstrb[2]) begin
                            memory[byte_index(data_addr + 32'd2)] <=
                                data_wdata[23:16];
                        end
                        if (data_wstrb[3]) begin
                            memory[byte_index(data_addr + 32'd3)] <=
                                data_wdata[31:24];
                        end
                    end
                end
            end else begin
                data_wait_count_q <= data_wait_count_q + 32'd1;
            end
        end else begin
            data_ready <= 1'b0;
            data_error <= 1'b0;
            data_wait_count_q <= 32'd0;
        end
    end

endmodule

