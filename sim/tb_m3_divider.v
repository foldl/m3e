`timescale 1ns/1ps

module tb_m3_divider;
    reg clk;
    reg reset_n;
    reg start;
    reg signed_mode;
    reg [31:0] numerator;
    reg [31:0] denominator;

    wire busy;
    wire done;
    wire [31:0] quotient;
    wire [31:0] remainder;
    wire divide_by_zero;
    wire signed_overflow;

    integer failure_count;
    integer wait_cycles;

    m3_divider dut (
        .clk(clk),
        .reset_n(reset_n),
        .start(start),
        .signed_mode(signed_mode),
        .numerator(numerator),
        .denominator(denominator),
        .busy(busy),
        .done(done),
        .quotient(quotient),
        .remainder(remainder),
        .divide_by_zero(divide_by_zero),
        .signed_overflow(signed_overflow)
    );

    always #5 clk = ~clk;

    task run_division;
        input        use_signed;
        input [31:0] numerator_value;
        input [31:0] denominator_value;
        input [31:0] expected_quotient;
        input [31:0] expected_remainder;
        input        expected_div_zero;
        input        expected_overflow;
        input [255:0] label;
        begin
            @(negedge clk);
            signed_mode = use_signed;
            numerator = numerator_value;
            denominator = denominator_value;
            start = 1'b1;
            @(negedge clk);
            start = 1'b0;

            wait_cycles = 0;
            while (!done && wait_cycles < 40) begin
                @(negedge clk);
                wait_cycles = wait_cycles + 1;
            end

            if (!done) begin
                $display("FAIL: %0s timed out", label);
                failure_count = failure_count + 1;
            end else begin
                if (quotient !== expected_quotient) begin
                    $display("FAIL: %0s quotient expected=%08x actual=%08x",
                             label, expected_quotient, quotient);
                    failure_count = failure_count + 1;
                end
                if (remainder !== expected_remainder) begin
                    $display("FAIL: %0s remainder expected=%08x actual=%08x",
                             label, expected_remainder, remainder);
                    failure_count = failure_count + 1;
                end
                if (divide_by_zero !== expected_div_zero) begin
                    $display("FAIL: %0s divide_by_zero expected=%0b actual=%0b",
                             label, expected_div_zero, divide_by_zero);
                    failure_count = failure_count + 1;
                end
                if (signed_overflow !== expected_overflow) begin
                    $display("FAIL: %0s overflow expected=%0b actual=%0b",
                             label, expected_overflow, signed_overflow);
                    failure_count = failure_count + 1;
                end
            end
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        start = 1'b0;
        signed_mode = 1'b0;
        numerator = 32'b0;
        denominator = 32'b0;
        failure_count = 0;
        wait_cycles = 0;

        repeat (3) @(posedge clk);
        reset_n = 1'b1;
        @(negedge clk);

        run_division(1'b0, 32'd100, 32'd7,
                     32'd14, 32'd2, 1'b0, 1'b0, "unsigned 100/7");
        run_division(1'b0, 32'd27057600, 32'd115200,
                     32'd234, 32'd100800, 1'b0, 1'b0,
                     "unsigned UART baud divisor");
        run_division(1'b0, 32'hFFFF_FFFF, 32'd1,
                     32'hFFFF_FFFF, 32'd0, 1'b0, 1'b0,
                     "unsigned max/1");
        run_division(1'b0, 32'hFFFF_FFFF, 32'h0001_0000,
                     32'h0000_FFFF, 32'h0000_FFFF, 1'b0, 1'b0,
                     "unsigned remainder boundary");

        // -7 / 3 = -2 remainder -1.
        run_division(1'b1, 32'hFFFF_FFF9, 32'd3,
                     32'hFFFF_FFFE, 32'hFFFF_FFFF, 1'b0, 1'b0,
                     "signed -7/3");

        // 7 / -3 = -2 remainder 1.
        run_division(1'b1, 32'd7, 32'hFFFF_FFFD,
                     32'hFFFF_FFFE, 32'd1, 1'b0, 1'b0,
                     "signed 7/-3");

        // -7 / -3 = 2 remainder -1.
        run_division(1'b1, 32'hFFFF_FFF9, 32'hFFFF_FFFD,
                     32'd2, 32'hFFFF_FFFF, 1'b0, 1'b0,
                     "signed -7/-3");

        run_division(1'b0, 32'h1234_5678, 32'd0,
                     32'd0, 32'h1234_5678, 1'b1, 1'b0,
                     "unsigned divide by zero");

        run_division(1'b1, 32'h8000_0000, 32'hFFFF_FFFF,
                     32'h8000_0000, 32'd0, 1'b0, 1'b1,
                     "signed INT_MIN/-1");

        // Back-to-back starts after completion.
        run_division(1'b0, 32'd0, 32'd9,
                     32'd0, 32'd0, 1'b0, 1'b0,
                     "zero numerator");

        if (failure_count == 0) begin
            $display("PASS: m3_divider");
            $finish;
        end else begin
            $display("FAIL: m3_divider had %0d error(s)", failure_count);
            $fatal(1, "m3_divider test failed.");
        end
    end
endmodule
