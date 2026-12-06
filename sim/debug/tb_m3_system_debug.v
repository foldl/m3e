`timescale 1ns/1ps

module tb_m3_system_debug;
    reg clk;
    reg reset_n;
    reg write_enable;
    reg read_enable;
    reg [31:0] address;
    reg [31:0] write_data;
    reg [3:0] write_strobes;
    wire [31:0] read_data;
    reg core_running;
    reg core_halted;
    reg instruction_retire;
    reg [31:0] instruction_pc;
    reg data_access;
    reg data_write;
    reg [31:0] data_address;
    reg [1:0] data_size;
    reg [31:0] data_value;
    reg [31:0] fetch_address;
    wire watchpoint_request;
    wire [31:0] watchpoint_pc;
    wire dwt_event_valid;
    wire [2:0] dwt_event_kind;
    wire [31:0] dwt_event_pc;
    wire [31:0] dwt_event_address;
    wire [31:0] dwt_event_data;
    wire fpb_breakpoint_valid;
    wire [31:0] fpb_breakpoint_address;
    wire fpb_remap_valid;
    wire [31:0] fpb_remap_address;

    integer failures;
    reg [31:0] read_value;

    m3_system_debug dut (
        .clk(clk), .reset_n(reset_n),
        .write_enable(write_enable), .read_enable(read_enable),
        .address(address), .write_data(write_data),
        .write_strobes(write_strobes), .read_data(read_data),
        .core_running(core_running), .core_halted(core_halted),
        .instruction_retire(instruction_retire),
        .instruction_pc(instruction_pc),
        .data_access(data_access), .data_write(data_write),
        .data_address(data_address), .data_size(data_size),
        .data_value(data_value), .fetch_address(fetch_address),
        .watchpoint_request(watchpoint_request),
        .watchpoint_pc(watchpoint_pc),
        .dwt_event_valid(dwt_event_valid),
        .dwt_event_kind(dwt_event_kind),
        .dwt_event_pc(dwt_event_pc),
        .dwt_event_address(dwt_event_address),
        .dwt_event_data(dwt_event_data),
        .fpb_breakpoint_valid(fpb_breakpoint_valid),
        .fpb_breakpoint_address(fpb_breakpoint_address),
        .fpb_remap_valid(fpb_remap_valid),
        .fpb_remap_address(fpb_remap_address)
    );

    always #5 clk = ~clk;

    task write_register;
        input [31:0] register_address;
        input [31:0] value;
        begin
            @(negedge clk);
            write_enable = 1'b1;
            address = register_address;
            write_data = value;
            write_strobes = 4'hF;
            @(negedge clk);
            write_enable = 1'b0;
        end
    endtask

    task read_register;
        input [31:0] register_address;
        output [31:0] value;
        begin
            @(negedge clk);
            read_enable = 1'b1;
            address = register_address;
            #1 value = read_data;
            @(negedge clk);
            read_enable = 1'b0;
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        write_enable = 1'b0;
        read_enable = 1'b0;
        address = 32'b0;
        write_data = 32'b0;
        write_strobes = 4'b0;
        core_running = 1'b1;
        core_halted = 1'b0;
        instruction_retire = 1'b0;
        instruction_pc = 32'b0;
        data_access = 1'b0;
        data_write = 1'b0;
        data_address = 32'b0;
        data_size = 2'd2;
        data_value = 32'b0;
        fetch_address = 32'b0;
        failures = 0;
        repeat (2) @(negedge clk);
        reset_n = 1'b1;

        read_register(32'hE0001000, read_value);
        if (read_value[31:28] !== 4'd3) begin
            $display("FAIL: DWT decode read=%08h", read_value);
            failures = failures + 1;
        end

        read_register(32'hE0002000, read_value);
        if (read_value[31:28] !== 4'd1 ||
            read_value[7:4] !== 4'd4) begin
            $display("FAIL: FPB decode read=%08h", read_value);
            failures = failures + 1;
        end

        write_register(32'hE0002000, 32'h0000_0003);
        write_register(32'hE0002008, 32'h0000_0141);
        fetch_address = 32'h0000_0140;
        #1;
        if (!fpb_breakpoint_valid ||
            fpb_breakpoint_address !== 32'h0000_0140) begin
            $display("FAIL: FPB breakpoint through system window");
            failures = failures + 1;
        end

        write_register(32'hE0001020, 32'h2000_0100);
        write_register(32'hE0001028, 32'h0000_0005);
        data_access = 1'b1;
        data_address = 32'h2000_0100;
        data_write = 1'b0;
        #1;
        if (!watchpoint_request ||
            watchpoint_pc !== instruction_pc) begin
            $display("FAIL: DWT watchpoint through system window");
            failures = failures + 1;
        end

        if (failures == 0)
            $display("PASS: m3_system_debug");
        else
            $display("FAIL: m3_system_debug (%0d failures)", failures);
        $finish;
    end
endmodule
