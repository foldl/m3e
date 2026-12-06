`timescale 1ns/1ps

// Instruction fetch and Thumb-2 assembly.
//
// This unit deliberately requests one halfword at a time. The external
// instruction port returns an aligned 32-bit word, so the fetch unit selects
// the addressed halfword. This trades bandwidth for a small, easy-to-follow
// controller and does not assume zero-wait-state memory.
module m3_fetch_unit (
    input  wire        clk,
    input  wire        reset_n,

    output wire        instr_req,
    output wire [31:0] instr_addr,
    input  wire [31:0] instr_rdata,
    input  wire        instr_ready,
    input  wire        instr_error,

    input  wire        redirect_valid,
    input  wire [31:0] redirect_addr,
    input  wire        instruction_accept,

    output wire        request_first,
    output reg         instruction_valid,
    output reg  [31:0] instruction_pc,
    output reg  [15:0] instruction_hw1,
    output reg  [15:0] instruction_hw2,
    output reg         instruction_is_32bit,
    output reg         fetch_error
);
    localparam [2:0] FETCH_IDLE      = 3'd0;
    localparam [2:0] FETCH_FIRST     = 3'd1;
    localparam [2:0] FETCH_GAP       = 3'd2;
    localparam [2:0] FETCH_SECOND    = 3'd3;
    localparam [2:0] FETCH_PRESENT   = 3'd4;

    reg [2:0]  state_q;
    reg [31:0] request_pc_q;
    reg [15:0] first_halfword_q;
    reg        first_is_32bit_q;
    reg        started_q;

    wire request_is_first = (state_q == FETCH_FIRST);
    wire request_is_second = (state_q == FETCH_SECOND);
    wire [15:0] selected_halfword = request_pc_q[1]
                                  ? instr_rdata[31:16]
                                  : instr_rdata[15:0];

    assign instr_req = request_is_first || request_is_second;
    assign instr_addr = request_pc_q;
    assign request_first = request_is_first;

    function is_thumb32_prefix;
        input [15:0] halfword;
        begin
            is_thumb32_prefix = (halfword[15:11] == 5'b11101) ||
                                (halfword[15:11] == 5'b11110) ||
                                (halfword[15:11] == 5'b11111);
        end
    endfunction

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state_q          <= FETCH_IDLE;
            request_pc_q     <= 32'b0;
            first_halfword_q <= 16'b0;
            first_is_32bit_q <= 1'b0;
            started_q        <= 1'b0;
            instruction_valid <= 1'b0;
            instruction_pc    <= 32'b0;
            instruction_hw1   <= 16'b0;
            instruction_hw2   <= 16'b0;
            instruction_is_32bit <= 1'b0;
            fetch_error       <= 1'b0;
        end else if (redirect_valid) begin
            // A control transfer discards any partially fetched instruction.
            state_q          <= FETCH_FIRST;
            request_pc_q     <= {redirect_addr[31:1], 1'b0};
            first_halfword_q <= 16'b0;
            first_is_32bit_q <= 1'b0;
            started_q        <= 1'b1;
            instruction_valid <= 1'b0;
            fetch_error       <= 1'b0;
        end else begin
            fetch_error <= 1'b0;

            case (state_q)
                FETCH_IDLE: begin
                    // request_pc_q already points at the next halfword after
                    // an accepted instruction.
                    if (started_q)
                        state_q <= FETCH_FIRST;
                end

                FETCH_FIRST: begin
                    if (instr_error) begin
                        state_q       <= FETCH_IDLE;
                        fetch_error   <= 1'b1;
                        instruction_valid <= 1'b0;
                    end else if (instr_ready) begin
                        first_halfword_q <= selected_halfword;
                        first_is_32bit_q <= is_thumb32_prefix(selected_halfword);
                        instruction_pc   <= request_pc_q;

                        if (is_thumb32_prefix(selected_halfword)) begin
                            // The second halfword is always the next halfword
                            // address, including across a word boundary.
                            // Pass through a request-low gap so the AXI command
                            // sees at least one request-low cycle before the
                            // second halfword request is issued.
                            request_pc_q <= request_pc_q + 32'd2;
                            state_q      <= FETCH_GAP;
                        end else begin
                            instruction_hw1 <= selected_halfword;
                            instruction_hw2 <= 16'b0;
                            instruction_is_32bit <= 1'b0;
                            instruction_valid <= 1'b1;
                            state_q <= FETCH_PRESENT;
                        end
                    end
                end

                FETCH_GAP: begin
                    // One complete cycle with instr_req low lets the
                    // burst-master request/ready protocol observe the
                    // boundary between the two halfwords.
                    state_q <= FETCH_SECOND;
                end

                FETCH_SECOND: begin
                    if (instr_error) begin
                        state_q       <= FETCH_IDLE;
                        fetch_error   <= 1'b1;
                        instruction_valid <= 1'b0;
                    end else if (instr_ready) begin
                        instruction_hw1 <= first_halfword_q;
                        instruction_hw2 <= selected_halfword;
                        instruction_is_32bit <= 1'b1;
                        instruction_valid <= 1'b1;
                        state_q <= FETCH_PRESENT;
                    end
                end

                FETCH_PRESENT: begin
                    if (instruction_accept) begin
                        instruction_valid <= 1'b0;
                        // FETCH_FIRST advances to the second halfword only
                        // after it recognizes a 32-bit prefix. Both instruction
                        // lengths therefore still need one final halfword
                        // advance at acceptance.
                        request_pc_q <= request_pc_q + 32'd2;
                        state_q <= FETCH_IDLE;
                    end
                end

                default: state_q <= FETCH_IDLE;
            endcase
        end
    end
endmodule

