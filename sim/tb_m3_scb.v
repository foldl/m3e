`timescale 1ns/1ps

module tb_m3_scb;
    reg         clk;
    reg         reset_n;
    reg         write_enable;
    reg  [11:0] register_offset;
    reg  [31:0] write_data;
    reg  [3:0]  write_strobes;
    wire [31:0] read_data;
    reg  [8:0]  current_exception;
    reg  [8:0]  pending_exception;
    reg         rettobase;
    reg         fault_status_set;
    reg  [31:0] cfsr_set_value;
    reg  [31:0] hfsr_set_value;
    reg  [31:0] mmfar_value;
    reg         mmfar_valid;
    reg  [31:0] bfar_value;
    reg         bfar_valid;
    wire [31:0] vtor;
    wire [2:0]  priority_group;
    wire        sysresetreq;
    wire        sleeponexit;
    wire        sleepdeep;
    wire        sevonevent;
    wire [2:0]  fault_enables;
    wire [23:0] shpr_priorities;

    integer failures;

    m3_scb dut (
        .clk(clk),
        .reset_n(reset_n),
        .write_enable(write_enable),
        .register_offset(register_offset),
        .write_data(write_data),
        .write_strobes(write_strobes),
        .read_data(read_data),
        .current_exception(current_exception),
        .pending_exception(pending_exception),
        .rettobase(rettobase),
        .fault_status_set(fault_status_set),
        .cfsr_set_value(cfsr_set_value),
        .hfsr_set_value(hfsr_set_value),
        .mmfar_value(mmfar_value),
        .mmfar_valid(mmfar_valid),
        .bfar_value(bfar_value),
        .bfar_valid(bfar_valid),
        .vtor(vtor),
        .priority_group(priority_group),
        .sysresetreq(sysresetreq),
        .sleeponexit(sleeponexit),
        .sleepdeep(sleepdeep),
        .sevonevent(sevonevent),
        .fault_enables(fault_enables),
        .shpr_priorities(shpr_priorities)
    );

    always #5 clk = ~clk;

    task scb_write;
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

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        write_enable = 1'b0;
        register_offset = 12'b0;
        write_data = 32'b0;
        write_strobes = 4'b0;
        current_exception = 9'b0;
        pending_exception = 9'b0;
        rettobase = 1'b1;
        fault_status_set = 1'b0;
        cfsr_set_value = 32'b0;
        hfsr_set_value = 32'b0;
        mmfar_value = 32'b0;
        mmfar_valid = 1'b0;
        bfar_value = 32'b0;
        bfar_valid = 1'b0;
        failures = 0;

        repeat (2) @(negedge clk);
        reset_n = 1'b1;
        register_offset = 12'hD00;
        #1;
        if (read_data !== 32'h410F_C231) begin
            $display("FAIL: CPUID expected=410fc231 actual=%08h", read_data);
            failures = failures + 1;
        end

        // A bad AIRCR key must have no effect.
        scb_write(12'hD0C, 32'hDEAD_0004);
        if (sysresetreq !== 1'b0) begin
            $display("FAIL: AIRCR accepted invalid VECTKEY");
            failures = failures + 1;
        end

        scb_write(12'hD0C, 32'h05FA_0504);
        if (sysresetreq !== 1'b1 || priority_group !== 3'd5) begin
            $display("FAIL: AIRCR valid write reset=%b group=%0d",
                     sysresetreq, priority_group);
            failures = failures + 1;
        end

        scb_write(12'hD08, 32'h2000_0123);
        if (vtor !== 32'h2000_0100) begin
            $display("FAIL: VTOR alignment expected=20000100 actual=%08h",
                     vtor);
            failures = failures + 1;
        end

        cfsr_set_value = 32'h0000_0200;
        hfsr_set_value = 32'h4000_0000;
        fault_status_set = 1'b1;
        @(negedge clk);
        fault_status_set = 1'b0;
        cfsr_set_value = 32'b0;
        hfsr_set_value = 32'b0;
        register_offset = 12'hD28;
        #1;
        if (read_data !== 32'h0000_0200) begin
            $display("FAIL: CFSR set expected=00000200 actual=%08h", read_data);
            failures = failures + 1;
        end
        scb_write(12'hD28, 32'h0000_0200);
        #1;
        if (read_data !== 32'b0) begin
            $display("FAIL: CFSR W1C");
            failures = failures + 1;
        end

        if (failures == 0)
            $display("PASS: m3_scb");
        else
            $display("FAIL: m3_scb (%0d failures)", failures);
        $finish;
    end
endmodule

