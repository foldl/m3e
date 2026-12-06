`timescale 1ns/1ps

module tb_m3_regfile;
    reg         clk;
    reg         reset_n;
    reg  [3:0]  read_addr_a;
    reg  [3:0]  read_addr_b;
    reg  [3:0]  read_addr_c;
    reg  [3:0]  read_addr_d;
    reg         write_enable;
    reg  [3:0]  write_addr;
    reg  [31:0] write_data;
    reg         use_process_sp;
    reg         sp_bank_override;
    reg         sp_bank_override_process;
    reg  [31:0] pc_value;
    wire [31:0] read_data_a;
    wire [31:0] read_data_b;
    wire [31:0] read_data_c;
    wire [31:0] read_data_d;
    wire [31:0] active_sp;
    wire [31:0] sp_main;
    wire [31:0] sp_process;

    integer failures;

    m3_regfile dut (
        .clk             (clk),
        .reset_n         (reset_n),
        .read_addr_a     (read_addr_a),
        .read_addr_b     (read_addr_b),
        .read_addr_c     (read_addr_c),
        .read_addr_d     (read_addr_d),
        .read_data_a     (read_data_a),
        .read_data_b     (read_data_b),
        .read_data_c     (read_data_c),
        .read_data_d     (read_data_d),
        .write_enable    (write_enable),
        .write_addr      (write_addr),
        .write_data      (write_data),
        .use_process_sp  (use_process_sp),
        .sp_bank_override(sp_bank_override),
        .sp_bank_override_process(sp_bank_override_process),
        .pc_value        (pc_value),
        .active_sp       (active_sp),
        .sp_main         (sp_main),
        .sp_process      (sp_process)
    );

    always #5 clk = ~clk;

    task check;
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

    task write_reg;
        input [3:0] address;
        input [31:0] value;
        begin
            @(negedge clk);
            write_addr = address;
            write_data = value;
            write_enable = 1'b1;
            @(negedge clk);
            write_enable = 1'b0;
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        read_addr_a = 4'd0;
        read_addr_b = 4'd0;
        read_addr_c = 4'd0;
        read_addr_d = 4'd0;
        write_enable = 1'b0;
        write_addr = 4'd0;
        write_data = 32'b0;
        use_process_sp = 1'b0;
        sp_bank_override = 1'b0;
        sp_bank_override_process = 1'b0;
        pc_value = 32'h0800_0100;
        failures = 0;

        repeat (2) @(negedge clk);
        reset_n = 1'b1;

        write_reg(4'd1, 32'h1234_5678);
        write_reg(4'd14, 32'h0800_0201);
        write_reg(4'd13, 32'h2000_0123);

        read_addr_a = 4'd1;
        #1 check(32'h1234_5678, read_data_a, "R1 read");
        read_addr_b = 4'd14;
        #1 check(32'h0800_0201, read_data_b, "LR read");
        read_addr_b = 4'd15;
        #1 check(32'h0800_0100, read_data_b, "PC read");
        read_addr_b = 4'd13;
        #1 check(32'h2000_0120, read_data_b, "SP alignment");

        use_process_sp = 1'b1;
        #1 check(32'h0000_0000, active_sp, "initial process SP bank");

        write_reg(4'd13, 32'h2000_0807);
        #1 check(32'h2000_0804, active_sp, "process SP write");
        use_process_sp = 1'b0;
        #1 check(32'h2000_0120, active_sp, "main SP unchanged");

        if (failures == 0)
            $display("PASS: m3_regfile");
        else
            $display("FAIL: m3_regfile (%0d failures)", failures);

        $finish;
    end
endmodule

