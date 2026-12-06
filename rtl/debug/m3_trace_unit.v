`timescale 1ns/1ps

// Compact educational trace packet queue.
//
// This is not an ETM/ITM packet encoder. It exposes instruction retirement,
// exception, FPB, watchpoint, and DWT events through one simple packet stream.
module m3_trace_unit (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        enable,

    input  wire        instruction_retire,
    input  wire [31:0] instruction_pc,

    input  wire        exception_event,
    input  wire        exception_enter,
    input  wire [8:0]  exception_number,

    input  wire        watchpoint_event,
    input  wire [31:0] watchpoint_pc,

    input  wire        fpb_event,
    input  wire [31:0] fpb_pc,

    input  wire        dwt_event,
    input  wire [2:0]  dwt_kind,
    input  wire [31:0] dwt_pc,
    input  wire [31:0] dwt_address,
    input  wire [31:0] dwt_data,

    output wire        trace_valid,
    input  wire        trace_ready,
    output wire [2:0]  trace_kind,
    output wire [31:0] trace_pc,
    output wire [31:0] trace_address,
    output wire [31:0] trace_data,
    output wire [8:0]  trace_exception,
    output reg         overflow
);
    localparam integer QUEUE_DEPTH = 4;

    localparam [2:0] TRACE_INSTRUCTION = 3'd1;
    localparam [2:0] TRACE_EXC_ENTRY   = 3'd2;
    localparam [2:0] TRACE_EXC_EXIT    = 3'd3;
    localparam [2:0] TRACE_WATCHPOINT  = 3'd4;
    localparam [2:0] TRACE_FPB         = 3'd5;
    localparam [2:0] TRACE_DWT         = 3'd6;

    reg [2:0]  kind_q [0:QUEUE_DEPTH-1];
    reg [31:0] pc_q [0:QUEUE_DEPTH-1];
    reg [31:0] address_q [0:QUEUE_DEPTH-1];
    reg [31:0] data_q [0:QUEUE_DEPTH-1];
    reg [8:0]  exception_q [0:QUEUE_DEPTH-1];
    reg [1:0]  head_q;
    reg [1:0]  tail_q;
    reg [2:0]  count_q;

    reg        push_valid;
    reg [2:0]  push_kind;
    reg [31:0] push_pc;
    reg [31:0] push_address;
    reg [31:0] push_data;
    reg [8:0]  push_exception;
    integer event_count;

    assign trace_valid = (count_q != 0);
    assign trace_kind = kind_q[head_q];
    assign trace_pc = pc_q[head_q];
    assign trace_address = address_q[head_q];
    assign trace_data = data_q[head_q];
    assign trace_exception = exception_q[head_q];

    // One event is accepted per cycle. If multiple sources report an event,
    // the fixed priority below is used and overflow records the lost packets.
    always @* begin
        push_valid = 1'b0;
        push_kind = 3'b0;
        push_pc = instruction_pc;
        push_address = 32'b0;
        push_data = 32'b0;
        push_exception = 9'b0;
        event_count = (enable && instruction_retire) +
                      (enable && exception_event) +
                      (enable && watchpoint_event) +
                      (enable && fpb_event) +
                      (enable && dwt_event);

        if (enable && fpb_event) begin
            push_valid = 1'b1;
            push_kind = TRACE_FPB;
            push_pc = fpb_pc;
        end else if (enable && watchpoint_event) begin
            push_valid = 1'b1;
            push_kind = TRACE_WATCHPOINT;
            push_pc = watchpoint_pc;
        end else if (enable && exception_event) begin
            push_valid = 1'b1;
            push_kind = exception_enter ? TRACE_EXC_ENTRY :
                                         TRACE_EXC_EXIT;
            push_exception = exception_number;
        end else if (enable && dwt_event) begin
            push_valid = 1'b1;
            push_kind = TRACE_DWT;
            push_pc = dwt_pc;
            push_address = dwt_address;
            push_data = {13'b0, dwt_kind};
        end else if (enable && instruction_retire) begin
            push_valid = 1'b1;
            push_kind = TRACE_INSTRUCTION;
            push_pc = instruction_pc;
        end
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            head_q <= 2'b0;
            tail_q <= 2'b0;
            count_q <= 3'b0;
            overflow <= 1'b0;
            kind_q[0] <= 3'b0;
            kind_q[1] <= 3'b0;
            kind_q[2] <= 3'b0;
            kind_q[3] <= 3'b0;
        end else begin
            if (trace_valid && trace_ready) begin
                head_q <= head_q + 1'b1;
                count_q <= count_q - 1'b1;
            end

            if (push_valid) begin
                if ((count_q == QUEUE_DEPTH) && !(trace_valid && trace_ready)) begin
                    overflow <= 1'b1;
                end else begin
                    kind_q[tail_q] <= push_kind;
                    pc_q[tail_q] <= push_pc;
                    address_q[tail_q] <= push_address;
                    data_q[tail_q] <= push_data;
                    exception_q[tail_q] <= push_exception;
                    tail_q <= tail_q + 1'b1;
                    if (!(trace_valid && trace_ready))
                        count_q <= count_q + 1'b1;
                end
            end

            if (event_count > 1)
                overflow <= 1'b1;
        end
    end
endmodule
