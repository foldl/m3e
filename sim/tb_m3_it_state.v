`timescale 1ns/1ps

module tb_m3_it_state;
    reg  [7:0] it_state;
    reg        flag_n;
    reg        flag_z;
    reg        flag_c;
    reg        flag_v;
    wire [3:0] current_condition;
    wire       in_it_block;
    wire       last_in_it_block;
    wire       condition_passed;
    wire [7:0] next_it_state;

    integer failures;

    m3_it_state dut (
        .it_state(it_state),
        .flag_n(flag_n),
        .flag_z(flag_z),
        .flag_c(flag_c),
        .flag_v(flag_v),
        .current_condition(current_condition),
        .in_it_block(in_it_block),
        .last_in_it_block(last_in_it_block),
        .condition_passed(condition_passed),
        .next_it_state(next_it_state)
    );

    task expect_condition;
        input expected;
        input [255:0] label;
        begin
            if (condition_passed !== expected) begin
                $display("FAIL: %0s expected=%b actual=%b",
                         label, expected, condition_passed);
                failures = failures + 1;
            end
        end
    endtask

    initial begin
        failures = 0;
        flag_n = 1'b0;
        flag_z = 1'b0;
        flag_c = 1'b0;
        flag_v = 1'b0;

        it_state = 8'b0000_0000;
        #1;
        expect_condition(1'b1, "AL condition");

        flag_z = 1'b1;
        it_state = 8'b0000_1000;
        #1 expect_condition(1'b1, "EQ passes");
        flag_z = 1'b0;
        #1 expect_condition(1'b0, "EQ fails");

        flag_z = 1'b0;
        it_state = 8'b0001_1000;
        #1 expect_condition(1'b1, "NE passes through inversion");

        flag_n = 1'b1;
        flag_v = 1'b0;
        it_state = 8'b1010_1000;
        #1 expect_condition(1'b0, "GE fails");
        flag_n = 1'b1;
        flag_v = 1'b1;
        #1 expect_condition(1'b1, "GE passes");

        it_state = 8'b1010_0100;
        #1;
        if (next_it_state !== 8'b1010_1000) begin
            $display("FAIL: IT advance expected=a8 actual=%02h", next_it_state);
            failures = failures + 1;
        end
        if (last_in_it_block !== 1'b0) begin
            $display("FAIL: first IT instruction reported as last");
            failures = failures + 1;
        end

        it_state = 8'b1010_1000;
        #1;
        if (next_it_state !== 8'b0000_0000) begin
            $display("FAIL: final IT clear expected=00 actual=%02h",
                     next_it_state);
            failures = failures + 1;
        end

        if (failures == 0)
            $display("PASS: m3_it_state");
        else
            $display("FAIL: m3_it_state (%0d failures)", failures);

        $finish;
    end
endmodule

