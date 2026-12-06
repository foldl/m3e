`timescale 1ns/1ps

module tb_m3_fpb;
    reg clk;
    reg reset_n;
    reg write_enable;
    reg [11:0] register_offset;
    reg [31:0] write_data;
    reg [3:0] write_strobes;
    wire [31:0] read_data;
    reg [31:0] fetch_address;
    wire breakpoint_valid;
    wire [31:0] breakpoint_address;
    wire remap_valid;
    wire [31:0] remap_address;

    integer failures;
    reg [31:0] read_value;

    m3_fpb dut (
        .clk(clk),
        .reset_n(reset_n),
        .write_enable(write_enable),
        .register_offset(register_offset),
        .write_data(write_data),
        .write_strobes(write_strobes),
        .read_data(read_data),
        .fetch_address(fetch_address),
        .breakpoint_valid(breakpoint_valid),
        .breakpoint_address(breakpoint_address),
        .remap_valid(remap_valid),
        .remap_address(remap_address)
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
            register_offset = offset;
            #1 value = read_data;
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
        register_offset = 12'b0;
        write_data = 32'b0;
        write_strobes = 4'b0;
        fetch_address = 32'b0;
        failures = 0;
        repeat (2) @(negedge clk);
        reset_n = 1'b1;

        register_read(12'h000, read_value);
        if (read_value[31:28] !== 4'h1 ||
            read_value[7:4] !== 4'd4 ||
            read_value[11:8] !== 4'd0) begin
            $display("FAIL: FP_CTRL ID value=%08h", read_value);
            failures = failures + 1;
        end

        // A write without FP_CTRL.KEY is ignored.
        register_write(12'h000, 32'h0000_0001);
        check_bit(1'b0, dut.enable_q, "FP_CTRL key enforcement");
        register_write(12'h000, 32'h0000_0003);
        check_bit(1'b1, dut.enable_q, "FP_CTRL enable");

        // Comparator 0: breakpoint at 0x00000100.
        register_write(12'h008, 32'h0000_0101);
        fetch_address = 32'h0000_0100;
        #1;
        check_bit(1'b1, breakpoint_valid, "exact halfword breakpoint");
        if (breakpoint_address !== 32'h0000_0100) begin
            $display("FAIL: breakpoint address=%08h", breakpoint_address);
            failures = failures + 1;
        end
        fetch_address = 32'h0000_0102;
        #1 check_bit(1'b0, breakpoint_valid, "nonmatching breakpoint");

        // Comparator 1 remaps Code word 0x200 to SRAM word 0x20002004.
        register_write(12'h004, 32'h2000_2000);
        register_write(12'h00C, 32'h8000_0200);
        fetch_address = 32'h0000_0202;
        #1;
        check_bit(1'b1, remap_valid, "Code-region remap match");
        if (remap_address !== 32'h2000_2004) begin
            $display("FAIL: remap address=%08h", remap_address);
            failures = failures + 1;
        end
        fetch_address = 32'h0000_0204;
        #1 check_bit(1'b0, remap_valid, "nonmatching remap");

        // Version-2 breakpoints can cover the full address space.
        register_write(12'h010, 32'h2000_1001);
        fetch_address = 32'h2000_1000;
        #1;
        check_bit(1'b1, breakpoint_valid,
                  "version-2 full-address breakpoint");

        register_write(12'h000, 32'h0000_0002);
        #1 check_bit(1'b0, breakpoint_valid, "global disable");

        if (failures == 0)
            $display("PASS: m3_fpb");
        else
            $display("FAIL: m3_fpb (%0d failures)", failures);
        $finish;
    end
endmodule
