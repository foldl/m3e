`timescale 1ns/1ps

module tb_m3_multiplier;
    reg [31:0] operand_a;
    reg [31:0] operand_b;
    reg        signed_mode;
    reg        accumulate;
    reg        subtract_accumulator;
    reg [31:0] accumulator_low;
    reg [31:0] accumulator_high;

    wire [31:0] product_low;
    wire [31:0] product_high;
    wire [63:0] product;
    wire [31:0] result_low;
    wire [31:0] result_high;
    wire [63:0] result;

    integer failure_count;

    m3_multiplier dut (
        .operand_a(operand_a),
        .operand_b(operand_b),
        .signed_mode(signed_mode),
        .accumulate(accumulate),
        .subtract_accumulator(subtract_accumulator),
        .accumulator_low(accumulator_low),
        .accumulator_high(accumulator_high),
        .product_low(product_low),
        .product_high(product_high),
        .product(product),
        .result_low(result_low),
        .result_high(result_high),
        .result(result)
    );

    task check_product;
        input [63:0] expected;
        input [255:0] label;
        begin
            if (product !== expected) begin
                $display("FAIL: %0s product expected=%016x actual=%016x",
                         label, expected, product);
                failure_count = failure_count + 1;
            end
        end
    endtask

    task check_result;
        input [63:0] expected;
        input [255:0] label;
        begin
            if (result !== expected) begin
                $display("FAIL: %0s result expected=%016x actual=%016x",
                         label, expected, result);
                failure_count = failure_count + 1;
            end
        end
    endtask

    initial begin
        operand_a = 32'b0;
        operand_b = 32'b0;
        signed_mode = 1'b0;
        accumulate = 1'b0;
        subtract_accumulator = 1'b0;
        accumulator_low = 32'b0;
        accumulator_high = 32'b0;
        failure_count = 0;
        #1;

        operand_a = 32'h0000_0007;
        operand_b = 32'h0000_0009;
        #1;
        check_product(64'h0000_0000_0000_003F, "unsigned small");

        operand_a = 32'hFFFF_FFFF;
        operand_b = 32'hFFFF_FFFF;
        #1;
        check_product(64'hFFFF_FFFE_0000_0001, "unsigned maximum square");

        signed_mode = 1'b1;
        #1;
        check_product(64'h0000_0000_0000_0001, "signed -1 square");

        operand_a = 32'h8000_0000;
        operand_b = 32'hFFFF_FFFF;
        #1;
        check_product(64'h0000_0000_8000_0000, "signed INT_MIN * -1");

        operand_a = 32'hFFFF_FFFE;
        operand_b = 32'h0000_0003;
        #1;
        check_product(64'hFFFF_FFFF_FFFF_FFFA, "signed negative");

        // MLA: low 32 bits of product plus a register accumulator.
        signed_mode = 1'b0;
        operand_a = 32'h0000_0011;
        operand_b = 32'h0000_0005;
        accumulate = 1'b1;
        accumulator_low = 32'h0000_0003;
        accumulator_high = 32'b0;
        #1;
        check_result(64'h0000_0000_0000_0058, "MLA");

        // MLS: accumulator - low product, or product - accumulator depending
        // on the caller's encoding. This unit implements product - accumulator.
        subtract_accumulator = 1'b1;
        accumulator_low = 32'h0000_0006;
        #1;
        check_result(64'h0000_0000_0000_004F, "MLS");

        // Long multiply with a carry into the upper half.
        operand_a = 32'hFFFF_FFFF;
        operand_b = 32'h0000_0002;
        accumulate = 1'b1;
        subtract_accumulator = 1'b0;
        accumulator_low = 32'h0000_0001;
        accumulator_high = 32'h0000_0002;
        #1;
        check_result(64'h0000_0003_FFFF_FFFF, "64-bit accumulate");

        if (failure_count == 0) begin
            $display("PASS: m3_multiplier");
            $finish;
        end else begin
            $display("FAIL: m3_multiplier had %0d error(s)", failure_count);
            $fatal(1, "m3_multiplier test failed.");
        end
    end
endmodule
