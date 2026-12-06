`timescale 1ns/1ps

module tb_m3_trace_unit;
    reg clk;
    reg reset_n;
    reg enable;
    reg instruction_retire;
    reg [31:0] instruction_pc;
    reg exception_event;
    reg exception_enter;
    reg [8:0] exception_number;
    reg watchpoint_event;
    reg [31:0] watchpoint_pc;
    reg fpb_event;
    reg [31:0] fpb_pc;
    reg dwt_event;
    reg [2:0] dwt_kind;
    reg [31:0] dwt_pc;
    reg [31:0] dwt_address;
    reg [31:0] dwt_data;
    wire trace_valid;
    reg trace_ready;
    wire [2:0] trace_kind;
    wire [31:0] trace_pc;
    wire [31:0] trace_address;
    wire [31:0] trace_data;
    wire [8:0] trace_exception;
    wire overflow;

    integer failures;

    m3_trace_unit dut (
        .clk(clk), .reset_n(reset_n), .enable(enable),
        .instruction_retire(instruction_retire),
        .instruction_pc(instruction_pc),
        .exception_event(exception_event),
        .exception_enter(exception_enter),
        .exception_number(exception_number),
        .watchpoint_event(watchpoint_event),
        .watchpoint_pc(watchpoint_pc),
        .fpb_event(fpb_event), .fpb_pc(fpb_pc),
        .dwt_event(dwt_event), .dwt_kind(dwt_kind),
        .dwt_pc(dwt_pc), .dwt_address(dwt_address),
        .dwt_data(dwt_data),
        .trace_valid(trace_valid), .trace_ready(trace_ready),
        .trace_kind(trace_kind), .trace_pc(trace_pc),
        .trace_address(trace_address), .trace_data(trace_data),
        .trace_exception(trace_exception), .overflow(overflow)
    );

    always #5 clk = ~clk;

    task clear_inputs;
        begin
            instruction_retire = 1'b0;
            exception_event = 1'b0;
            watchpoint_event = 1'b0;
            fpb_event = 1'b0;
            dwt_event = 1'b0;
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        enable = 1'b1;
        clear_inputs();
        instruction_pc = 32'b0;
        exception_enter = 1'b1;
        exception_number = 9'b0;
        watchpoint_pc = 32'b0;
        fpb_pc = 32'b0;
        dwt_kind = 3'b0;
        dwt_pc = 32'b0;
        dwt_address = 32'b0;
        dwt_data = 32'b0;
        trace_ready = 1'b0;
        failures = 0;
        repeat (2) @(negedge clk);
        reset_n = 1'b1;

        // Queue: instruction, exception entry, watchpoint, DWT.
        instruction_pc = 32'h0000_0100;
        instruction_retire = 1'b1;
        @(negedge clk);
        clear_inputs();
        exception_enter = 1'b1;
        exception_number = 9'd4;
        exception_event = 1'b1;
        @(negedge clk);
        clear_inputs();
        watchpoint_pc = 32'h0000_0200;
        watchpoint_event = 1'b1;
        @(negedge clk);
        clear_inputs();
        dwt_event = 1'b1;
        dwt_kind = 3'd2;
        dwt_pc = 32'h0000_0300;
        dwt_address = 32'h2000_0000;
        dwt_data = 32'h1234_5678;
        @(negedge clk);
        clear_inputs();

        if (trace_kind !== 3'd1 || trace_pc !== 32'h0000_0100) begin
            $display("FAIL: first trace packet kind=%0d pc=%08h",
                     trace_kind, trace_pc);
            failures = failures + 1;
        end
        trace_ready = 1'b1;
        @(negedge clk);
        if (trace_kind !== 3'd2 || trace_exception !== 9'd4) begin
            $display("FAIL: exception trace kind=%0d exception=%0d",
                     trace_kind, trace_exception);
            failures = failures + 1;
        end
        @(negedge clk);
        if (trace_kind !== 3'd4 || trace_pc !== 32'h0000_0200) begin
            $display("FAIL: watchpoint trace kind=%0d pc=%08h",
                     trace_kind, trace_pc);
            failures = failures + 1;
        end
        @(negedge clk);
        if (trace_kind !== 3'd6 ||
            trace_address !== 32'h2000_0000 ||
            trace_data[2:0] !== 3'd2 || trace_pc !== 32'h0000_0300) begin
            $display("FAIL: DWT trace kind=%0d pc=%08h addr=%08h data=%08h",
                     trace_kind, trace_pc, trace_address, trace_data);
            failures = failures + 1;
        end
        @(negedge clk);
        if (trace_valid) begin
            $display("FAIL: trace queue did not drain");
            failures = failures + 1;
        end
        trace_ready = 1'b0;

        enable = 1'b0;
        instruction_retire = 1'b1;
        @(negedge clk);
        instruction_retire = 1'b0;
        if (trace_valid) begin
            failures = failures + 1;
            $display("FAIL: disabled trace accepted a packet");
        end
        enable = 1'b1;

        if (failures == 0)
            $display("PASS: m3_trace_unit");
        else
            $display("FAIL: m3_trace_unit (%0d failures)", failures);
        $finish;
    end
endmodule
