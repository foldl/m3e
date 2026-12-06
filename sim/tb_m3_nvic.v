`timescale 1ns/1ps

module tb_m3_nvic;
    reg         clk;
    reg         reset_n;
    reg  [15:0] irq;
    reg         write_enable;
    reg  [11:0] register_offset;
    reg  [31:0] write_data;
    reg  [3:0]  write_strobes;
    wire [31:0] read_data;
    reg         activate_enable;
    reg  [3:0]  activate_index;
    reg         deactivate_enable;
    reg  [3:0]  deactivate_index;
    wire [15:0] enabled_irq;
    wire [15:0] pending_irq;
    wire [15:0] active_irq;
    wire [127:0] priority_flat;

    integer failures;

    m3_nvic dut (
        .clk(clk),
        .reset_n(reset_n),
        .irq(irq),
        .write_enable(write_enable),
        .register_offset(register_offset),
        .write_data(write_data),
        .write_strobes(write_strobes),
        .read_data(read_data),
        .activate_enable(activate_enable),
        .activate_index(activate_index),
        .deactivate_enable(deactivate_enable),
        .deactivate_index(deactivate_index),
        .enabled_irq(enabled_irq),
        .pending_irq(pending_irq),
        .active_irq(active_irq),
        .priority_flat(priority_flat)
    );

    always #5 clk = ~clk;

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

    task nvic_write;
        input [11:0] offset;
        input [31:0] value;
        input [3:0] strobes;
        begin
            @(negedge clk);
            write_enable = 1'b1;
            register_offset = offset;
            write_data = value;
            write_strobes = strobes;
            @(negedge clk);
            write_enable = 1'b0;
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        irq = 16'b0;
        write_enable = 1'b0;
        register_offset = 12'b0;
        write_data = 32'b0;
        write_strobes = 4'b0;
        activate_enable = 1'b0;
        activate_index = 4'b0;
        deactivate_enable = 1'b0;
        deactivate_index = 4'b0;
        failures = 0;

        repeat (2) @(negedge clk);
        reset_n = 1'b1;

        nvic_write(12'h100, 32'h0001_0005, 4'hF);
        if (enabled_irq !== 16'h0005) begin
            $display("FAIL: enable expected=0005 actual=%04h", enabled_irq);
            failures = failures + 1;
        end

        @(negedge clk);
        irq = 16'h0010;
        @(negedge clk);
        irq = 16'b0;
        if (pending_irq !== 16'h0010) begin
            $display("FAIL: rising edge pending expected=0010 actual=%04h",
                     pending_irq);
            failures = failures + 1;
        end

        register_offset = 12'h200;
        #1 check_word(32'h0000_0010, read_data, "pending register read");

        @(negedge clk);
        activate_enable = 1'b1;
        activate_index = 4'd4;
        @(negedge clk);
        activate_enable = 1'b0;
        if (active_irq !== 16'h0010 || pending_irq !== 16'h0000) begin
            $display("FAIL: activate active=%04h pending=%04h",
                     active_irq, pending_irq);
            failures = failures + 1;
        end

        nvic_write(12'h408, 32'hA0C0_5040, 4'hF);
        if (priority_flat[71:64] !== 8'h40 ||
            priority_flat[79:72] !== 8'h50) begin
            $display("FAIL: priority bytes 8/9 actual=%02h/%02h",
                     priority_flat[71:64], priority_flat[79:72]);
            failures = failures + 1;
        end

        register_offset = 12'h408;
        #1 check_word(32'hA0C0_5040, read_data, "priority register read");

        @(negedge clk);
        deactivate_enable = 1'b1;
        deactivate_index = 4'd4;
        @(negedge clk);
        deactivate_enable = 1'b0;
        if (active_irq !== 16'h0000) begin
            $display("FAIL: deactivate active=%04h", active_irq);
            failures = failures + 1;
        end

        if (failures == 0)
            $display("PASS: m3_nvic");
        else
            $display("FAIL: m3_nvic (%0d failures)", failures);
        $finish;
    end
endmodule

