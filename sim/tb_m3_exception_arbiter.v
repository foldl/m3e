`timescale 1ns/1ps

module tb_m3_exception_arbiter;
    reg  [15:0]  irq_pending;
    reg  [15:0]  irq_enabled;
    reg  [127:0] irq_priority_flat;
    reg  [7:0]   svcall_priority;
    reg  [7:0]   pendsv_priority;
    reg  [7:0]   systick_priority;
    reg          nmi_pending;
    reg          hardfault_pending;
    reg          svcall_pending;
    reg          pendsv_pending;
    reg          systick_pending;
    reg          primask;
    reg          faultmask;
    reg  [7:0]   basepri;
    reg  [2:0]   priority_group;
    reg  [8:0]   current_priority;
    wire         selected_valid;
    wire [8:0]   selected_exception;
    wire [7:0]   selected_priority;
    wire         selected_is_external;

    integer failures;

    m3_exception_arbiter dut (
        .irq_pending(irq_pending),
        .irq_enabled(irq_enabled),
        .irq_priority_flat(irq_priority_flat),
        .svcall_priority(svcall_priority),
        .pendsv_priority(pendsv_priority),
        .systick_priority(systick_priority),
        .nmi_pending(nmi_pending),
        .hardfault_pending(hardfault_pending),
        .svcall_pending(svcall_pending),
        .pendsv_pending(pendsv_pending),
        .systick_pending(systick_pending),
        .primask(primask),
        .faultmask(faultmask),
        .basepri(basepri),
        .priority_group(priority_group),
        .current_priority(current_priority),
        .selected_valid(selected_valid),
        .selected_exception(selected_exception),
        .selected_priority(selected_priority),
        .selected_is_external(selected_is_external)
    );

    initial begin
        irq_pending = 16'b0;
        irq_enabled = 16'b0;
        irq_priority_flat = 128'b0;
        svcall_priority = 8'd0;
        pendsv_priority = 8'd0;
        systick_priority = 8'd0;
        nmi_pending = 1'b0;
        hardfault_pending = 1'b0;
        svcall_pending = 1'b0;
        pendsv_pending = 1'b0;
        systick_pending = 1'b0;
        primask = 1'b0;
        faultmask = 1'b0;
        basepri = 8'b0;
        priority_group = 3'd0;
        current_priority = 9'd256;
        failures = 0;
        #1;

        if (selected_valid) begin
            $display("FAIL: idle arbiter selected an exception");
            failures = failures + 1;
        end

        irq_pending = 16'h0004;
        irq_enabled = 16'h0004;
        irq_priority_flat[7:0] = 8'h80;
        irq_priority_flat[23:16] = 8'h40;
        #1;
        if (!selected_valid || selected_exception !== 9'd18 ||
            !selected_is_external) begin
            $display("FAIL: external priority selection exc=%0d valid=%b",
                     selected_exception, selected_valid);
            failures = failures + 1;
        end

        primask = 1'b1;
        #1;
        if (selected_valid) begin
            $display("FAIL: PRIMASK did not mask external interrupt");
            failures = failures + 1;
        end
        nmi_pending = 1'b1;
        #1;
        if (!selected_valid || selected_exception !== 9'd2) begin
            $display("FAIL: NMI did not bypass PRIMASK");
            failures = failures + 1;
        end

        nmi_pending = 1'b0;
        primask = 1'b0;
        current_priority = 9'd80;
        #1;
        if (!selected_valid || selected_exception !== 9'd18) begin
            $display("FAIL: higher-priority own priority");
            failures = failures + 1;
        end

        current_priority = 9'd32;
        #1;
        if (selected_valid) begin
            $display("FAIL: equal/higher threshold should block valid=%b exc=%0d pri=%02h",
                     selected_valid, selected_exception, selected_priority);
            failures = failures + 1;
        end

        irq_pending = 16'b0;
        basepri = 8'h50;
        pendsv_pending = 1'b1;
        pendsv_priority = 8'h60;
        systick_pending = 1'b1;
        systick_priority = 8'h20;
        current_priority = 9'd256;
        #1;
        if (!selected_valid || selected_exception !== 9'd15 ||
            selected_is_external) begin
            $display("FAIL: BASEPRI/general priority selection");
            failures = failures + 1;
        end

        if (failures == 0)
            $display("PASS: m3_exception_arbiter");
        else
            $display("FAIL: m3_exception_arbiter (%0d failures)", failures);
        $finish;
    end
endmodule

