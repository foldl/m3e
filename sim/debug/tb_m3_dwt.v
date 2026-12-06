`timescale 1ns/1ps

module tb_m3_dwt;
    reg clk;
    reg reset_n;
    reg write_enable;
    reg read_enable;
    reg [11:0] register_offset;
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
    wire watchpoint_request;
    wire [31:0] watchpoint_pc;
    wire event_valid;
    wire [2:0] event_kind;
    wire [31:0] event_pc;
    wire [31:0] event_address;
    wire [31:0] event_data;

    integer failures;
    reg [31:0] read_value;

    m3_dwt dut (
        .clk(clk),
        .reset_n(reset_n),
        .write_enable(write_enable),
        .read_enable(read_enable),
        .register_offset(register_offset),
        .write_data(write_data),
        .write_strobes(write_strobes),
        .read_data(read_data),
        .core_running(core_running),
        .core_halted(core_halted),
        .instruction_retire(instruction_retire),
        .instruction_pc(instruction_pc),
        .data_access(data_access),
        .data_write(data_write),
        .data_address(data_address),
        .data_size(data_size),
        .data_value(data_value),
        .watchpoint_request(watchpoint_request),
        .watchpoint_pc(watchpoint_pc),
        .event_valid(event_valid),
        .event_kind(event_kind),
        .event_pc(event_pc),
        .event_address(event_address),
        .event_data(event_data)
    );

    always #5 clk = ~clk;

    task register_write;
        input [11:0] offset;
        input [31:0] value;
        begin
            @(negedge clk);
            write_enable = 1'b1;
            register_offset = offset;
            write_data = value;
            write_strobes = 4'hF;
            @(negedge clk);
            write_enable = 1'b0;
        end
    endtask

    task register_read;
        input [11:0] offset;
        output [31:0] value;
        begin
            @(negedge clk);
            register_offset = offset;
            read_enable = 1'b1;
            #1 value = read_data;
            @(negedge clk);
            read_enable = 1'b0;
        end
    endtask

    task check_bit;
        input expected;
        input actual;
        input [255:0] label;
        begin
            if (expected !== actual) begin
                $display("FAIL: %0s expected=%b actual=%b",
                         label, expected, actual);
                failures = failures + 1;
            end
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        write_enable = 1'b0;
        read_enable = 1'b0;
        register_offset = 12'b0;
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
        failures = 0;
        repeat (2) @(negedge clk);
        reset_n = 1'b1;

        register_read(12'h000, read_value);
        if (read_value[31:28] !== 4'd3 ||
            read_value[25] !== 1'b0 ||
            read_value[24] !== 1'b1) begin
            $display("FAIL: DWT_CTRL ID value=%08h", read_value);
            failures = failures + 1;
        end

        // Enable the cycle counter and verify PC sampling.
        register_write(12'h000, 32'h0000_0001);
        repeat (4) @(posedge clk);
        register_write(12'h004, 32'h0000_0000);
        repeat (3) @(posedge clk);
        register_read(12'h004, read_value);
        if (read_value < 2 || read_value > 5) begin
            $display("FAIL: DWT CYCCNT=%0d", read_value);
            failures = failures + 1;
        end
        @(negedge clk);
        instruction_pc = 32'h0000_0122;
        instruction_retire = 1'b1;
        @(negedge clk);
        instruction_retire = 1'b0;
        register_read(12'h01C, read_value);
        if (read_value !== 32'h0000_0122) begin
            $display("FAIL: DWT PCSR=%08h internal=%08h retire=%b halted=%b offset=%03h",
                     read_value, dut.pc_sample_q, instruction_retire,
                     core_halted, register_offset);
            failures = failures + 1;
        end
        core_halted = 1'b1;
        register_read(12'h01C, read_value);
        if (read_value !== 32'hFFFF_FFFF) begin
            $display("FAIL: halted DWT PCSR=%08h", read_value);
            failures = failures + 1;
        end
        core_halted = 1'b0;

        // Comparator 0: PC watchpoint.
        register_write(12'h020, 32'h0000_0140);
        register_write(12'h028, 32'h0000_0004);
        @(negedge clk);
        instruction_pc = 32'h0000_0140;
        instruction_retire = 1'b1;
        #1 check_bit(1'b1, watchpoint_request, "PC watchpoint");
        if (watchpoint_pc !== 32'h0000_0140) begin
            $display("FAIL: watchpoint PC=%08h", watchpoint_pc);
            failures = failures + 1;
        end
        @(negedge clk);
        instruction_retire = 1'b0;
        register_read(12'h028, read_value);
        if (read_value[24] !== 1'b1) begin
            $display("FAIL: DWT MATCHED not sticky");
            failures = failures + 1;
        end
        register_read(12'h028, read_value);
        if (read_value[24] !== 1'b0) begin
            $display("FAIL: DWT MATCHED not cleared on read");
            failures = failures + 1;
        end

        // Comparator 1: read watchpoint with a 16-byte mask.
        register_write(12'h030, 32'h0000_0200);
        register_write(12'h034, 32'h0000_0004);
        register_write(12'h038, 32'h0000_0005);
        data_access = 1'b1;
        data_write = 1'b0;
        data_address = 32'h0000_0208;
        data_value = 32'hCAFE_BABE;
        #1 check_bit(1'b1, watchpoint_request, "masked read watchpoint");
        data_write = 1'b1;
        #1 check_bit(1'b0, watchpoint_request, "write ignored by read comparator");
        data_access = 1'b0;

        // Comparator 2: write watchpoint.
        register_write(12'h040, 32'h0000_0300);
        register_write(12'h048, 32'h0000_0006);
        data_access = 1'b1;
        data_write = 1'b1;
        data_address = 32'h0000_0300;
        #1 check_bit(1'b1, watchpoint_request, "write watchpoint");
        data_write = 1'b0;
        #1 check_bit(1'b0, watchpoint_request,
                     "read ignored by write comparator");
        data_access = 1'b0;

        // Comparator 3: address-matched data trace event.
        register_write(12'h050, 32'h0000_0400);
        register_write(12'h058, 32'h0000_0002);
        data_access = 1'b1;
        data_write = 1'b0;
        data_address = 32'h0000_0400;
        data_value = 32'h1234_5678;
        #1;
        check_bit(1'b1, event_valid, "DWT data trace event");
        check_bit(event_kind == 3'd2, 1'b1, "DWT data event kind");
        if (event_address !== 32'h0000_0400 ||
            event_data !== 32'h1234_5678) begin
            $display("FAIL: DWT trace address/data=%08h/%08h",
                     event_address, event_data);
            failures = failures + 1;
        end
        data_access = 1'b0;

        if (failures == 0)
            $display("PASS: m3_dwt");
        else
            $display("FAIL: m3_dwt (%0d failures)", failures);
        $finish;
    end
endmodule
