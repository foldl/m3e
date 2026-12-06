`timescale 1ns/1ps

module tb_m3_address_unit;
    reg  [31:0] base;
    reg  [31:0] offset;
    reg         add_offset;
    reg         pre_index;
    reg         writeback;
    reg  [1:0]  access_size;
    wire [31:0] effective_address;
    wire [31:0] base_writeback;
    wire        alignment_fault;
    wire [1:0]  byte_lane_offset;

    integer failures;

    m3_address_unit dut (
        .base(base),
        .offset(offset),
        .add_offset(add_offset),
        .pre_index(pre_index),
        .writeback(writeback),
        .access_size(access_size),
        .effective_address(effective_address),
        .base_writeback(base_writeback),
        .alignment_fault(alignment_fault),
        .byte_lane_offset(byte_lane_offset)
    );

    task check_word;
        input [31:0] expected;
        input [31:0] actual;
        input [255:0] label;
        begin
            if (expected !== actual) begin
                $display("FAIL: %0s expected=%08h actual=%08h",
                         label, expected, actual);
                failures = failures + 1;
            end
        end
    endtask

    initial begin
        failures = 0;
        base = 32'h2000_1000;
        offset = 32'h14;
        add_offset = 1'b1;
        pre_index = 1'b1;
        writeback = 1'b1;
        access_size = 2'd2;
        #1;
        check_word(32'h2000_1014, effective_address, "pre-index add");
        check_word(32'h2000_1014, base_writeback, "pre-index writeback");
        if (alignment_fault !== 1'b0) begin
            $display("FAIL: aligned word flagged");
            failures = failures + 1;
        end

        pre_index = 1'b0;
        add_offset = 1'b0;
        offset = 32'h3;
        #1;
        check_word(32'h2000_1000, effective_address, "post-index address");
        check_word(32'h2000_0ffd, base_writeback, "post-index subtract");

        pre_index = 1'b1;
        add_offset = 1'b0;
        offset = 32'h0;
        base = 32'h2000_1002;
        access_size = 2'd1;
        #1;
        if (alignment_fault !== 1'b0) begin
            $display("FAIL: aligned halfword flagged");
            failures = failures + 1;
        end
        base = 32'h2000_1001;
        #1;
        if (alignment_fault !== 1'b1) begin
            $display("FAIL: unaligned halfword not flagged");
            failures = failures + 1;
        end

        if (byte_lane_offset !== 2'b01) begin
            $display("FAIL: byte lane expected=01 actual=%b", byte_lane_offset);
            failures = failures + 1;
        end

        if (failures == 0)
            $display("PASS: m3_address_unit");
        else
            $display("FAIL: m3_address_unit (%0d failures)", failures);
        $finish;
    end
endmodule

