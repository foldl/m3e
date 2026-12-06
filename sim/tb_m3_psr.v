`timescale 1ns/1ps

module tb_m3_psr;
    reg         clk;
    reg         reset_n;
    reg         alu_flags_write;
    reg  [4:0]  alu_flags_nzcvq;
    reg         msr_apsr_write;
    reg  [31:0] msr_apsr_value;
    reg         it_write;
    reg  [7:0]  it_value;
    reg         it_clear;
    reg         exception_entry;
    reg  [8:0]  exception_number;
    reg         exception_thumb_state;
    reg         exception_return;
    reg  [31:0] returned_xpsr;
    reg         thumb_clear;
    reg         debug_write;
    reg  [31:0] debug_value;

    wire        flag_n;
    wire        flag_z;
    wire        flag_c;
    wire        flag_v;
    wire        flag_q;
    wire [8:0]  current_exception;
    wire [7:0]  it_state;
    wire        thumb_state;
    wire [31:0] xpsr_value;

    integer failures;

    m3_psr dut (
        .clk(clk),
        .reset_n(reset_n),
        .alu_flags_write(alu_flags_write),
        .alu_flags_nzcvq(alu_flags_nzcvq),
        .msr_apsr_write(msr_apsr_write),
        .msr_apsr_value(msr_apsr_value),
        .it_write(it_write),
        .it_value(it_value),
        .it_clear(it_clear),
        .exception_entry(exception_entry),
        .exception_number(exception_number),
        .exception_thumb_state(exception_thumb_state),
        .exception_return(exception_return),
        .returned_xpsr(returned_xpsr),
        .thumb_clear(thumb_clear),
        .debug_write(debug_write),
        .debug_value(debug_value),
        .flag_n(flag_n),
        .flag_z(flag_z),
        .flag_c(flag_c),
        .flag_v(flag_v),
        .flag_q(flag_q),
        .current_exception(current_exception),
        .it_state(it_state),
        .thumb_state(thumb_state),
        .xpsr_value(xpsr_value)
    );

    always #5 clk = ~clk;

    task check_byte;
        input expected;
        input actual;
        input [255:0] label;
        begin
            if (expected !== actual) begin
                $display("FAIL: %0s expected=%b actual=%b", label, expected, actual);
                failures = failures + 1;
            end
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        alu_flags_write = 1'b0;
        alu_flags_nzcvq = 5'b0;
        msr_apsr_write = 1'b0;
        msr_apsr_value = 32'b0;
        it_write = 1'b0;
        it_value = 8'b0;
        it_clear = 1'b0;
        exception_entry = 1'b0;
        exception_number = 9'b0;
        exception_thumb_state = 1'b1;
        exception_return = 1'b0;
        returned_xpsr = 32'b0;
        thumb_clear = 1'b0;
        debug_write = 1'b0;
        debug_value = 32'b0;
        failures = 0;

        repeat (2) @(negedge clk);
        reset_n = 1'b1;
        #1;
        check_byte(1'b1, thumb_state, "reset Thumb state");
        check_byte(1'b0, flag_n, "reset N");
        if (current_exception !== 9'b0) begin
            $display("FAIL: reset exception number");
            failures = failures + 1;
        end

        @(negedge clk);
        alu_flags_write = 1'b1;
        alu_flags_nzcvq = 5'b10101;
        @(negedge clk);
        alu_flags_write = 1'b0;
        check_byte(1'b1, flag_n, "ALU N");
        check_byte(1'b0, flag_z, "ALU Z");
        check_byte(1'b1, flag_c, "ALU C");
        check_byte(1'b0, flag_v, "ALU V");
        check_byte(1'b1, flag_q, "ALU Q");

        @(negedge clk);
        it_write = 1'b1;
        it_value = 8'b1110_0001;
        @(negedge clk);
        it_write = 1'b0;
        if (it_state !== 8'b1110_0001) begin
            $display("FAIL: IT write expected=11100001 actual=%b", it_state);
            failures = failures + 1;
        end

        @(negedge clk);
        exception_entry = 1'b1;
        exception_number = 9'd16;
        @(negedge clk);
        exception_entry = 1'b0;
        if (current_exception !== 9'd16) begin
            $display("FAIL: exception entry expected=16 actual=%0d",
                     current_exception);
            failures = failures + 1;
        end
        if (it_state !== 8'b0) begin
            $display("FAIL: exception entry did not clear IT");
            failures = failures + 1;
        end

        @(negedge clk);
        exception_return = 1'b1;
        returned_xpsr = 32'hF100_0000;
        @(negedge clk);
        exception_return = 1'b0;
        check_byte(1'b1, flag_n, "restored N");
        check_byte(1'b1, flag_z, "restored Z");
        check_byte(1'b1, flag_c, "restored C");
        check_byte(1'b1, flag_v, "restored V");
        check_byte(1'b1, thumb_state, "restored Thumb");
        if (current_exception !== 9'b0) begin
            $display("FAIL: restored IPSR");
            failures = failures + 1;
        end

        if (failures == 0)
            $display("PASS: m3_psr");
        else
            $display("FAIL: m3_psr (%0d failures)", failures);

        $finish;
    end
endmodule

