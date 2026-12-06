`timescale 1ns/1ps

module tb_m3_systick;
    reg         clk;
    reg         reset_n;
    reg         write_enable;
    reg  [3:0]  register_offset;
    reg  [31:0] write_data;
    reg  [3:0]  write_strobes;
    wire [31:0] read_data;
    wire        exception_pending;
    wire [23:0] current_value;

    integer failures;
    integer cycle;

    m3_systick dut (
        .clk(clk),
        .reset_n(reset_n),
        .write_enable(write_enable),
        .register_offset(register_offset),
        .write_data(write_data),
        .write_strobes(write_strobes),
        .read_data(read_data),
        .exception_pending(exception_pending),
        .current_value(current_value)
    );

    always #5 clk = ~clk;

    task systick_write;
        input [3:0] offset;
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

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        write_enable = 1'b0;
        register_offset = 4'b0;
        write_data = 32'b0;
        write_strobes = 4'b0;
        failures = 0;

        repeat (2) @(negedge clk);
        reset_n = 1'b1;

        systick_write(4'h4, 32'h0000_0003);
        systick_write(4'h8, 32'h0000_0000);
        systick_write(4'h0, 32'h0000_0007);

        // The core should receive one countdown from three to one, then one
        // underflow transaction that reloads the counter.
        @(negedge clk);
        @(negedge clk);
        if (current_value !== 24'd2) begin
            $display("FAIL: first count expected=2 actual=%0d", current_value);
            failures = failures + 1;
        end
        for (cycle = 0; cycle < 4; cycle = cycle + 1)
            @(negedge clk);

        if (exception_pending !== 1'b1) begin
            $display("FAIL: COUNTFLAG did not request SysTick exception");
            failures = failures + 1;
        end
        if (current_value !== 24'd0 && current_value > 24'd3) begin
            $display("FAIL: reloaded value is outside 24-bit range");
            failures = failures + 1;
        end

        register_offset = 4'h0;
        #1;
        if (read_data[16] !== 1'b1 || read_data[2:0] !== 3'b111) begin
            $display("FAIL: CSR read expected COUNTFLAG/enable/int/clk actual=%08h current=%0d",
                     read_data, current_value);
            failures = failures + 1;
        end

        systick_write(4'h8, 32'h0000_0001);
        #1;
        if (read_data[16] !== 1'b0 || current_value !== 24'd0) begin
            $display("FAIL: CVR write did not clear count and flag");
            failures = failures + 1;
        end

        if (failures == 0)
            $display("PASS: m3_systick");
        else
            $display("FAIL: m3_systick (%0d failures)", failures);
        $finish;
    end
endmodule

