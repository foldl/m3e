`timescale 1ns/1ps

// Exception priority selector for the M3E-1 core.
//
// NMI and HardFault bypass configurable masks. Other exceptions become
// eligible only when their group priority is numerically lower than the
// current execution threshold. Equal-priority exceptions do not preempt.
module m3_exception_arbiter (
    input  wire [15:0]  irq_pending,
    input  wire [15:0]  irq_enabled,
    input  wire [127:0] irq_priority_flat,
    input  wire [7:0]   svcall_priority,
    input  wire [7:0]   pendsv_priority,
    input  wire [7:0]   systick_priority,

    input  wire         nmi_pending,
    input  wire         hardfault_pending,
    input  wire         svcall_pending,
    input  wire         pendsv_pending,
    input  wire         systick_pending,

    input  wire         primask,
    input  wire         faultmask,
    input  wire [7:0]   basepri,
    input  wire [2:0]   priority_group,
    input  wire [8:0]   current_priority,

    output reg          selected_valid,
    output reg  [8:0]   selected_exception,
    output reg  [7:0]   selected_priority,
    output reg          selected_is_external
);
    reg [8:0] threshold;
    reg [7:0] group_mask;
    reg [8:0] best_exception;
    reg [7:0] best_priority;
    reg       best_external;
    reg       candidate_valid;
    reg [7:0] candidate_priority;
    integer index;

    always @* begin
        // A smaller numeric priority is more urgent. An active exception uses
        // its own priority as the preemption threshold.
        threshold = current_priority;
        if (primask && threshold > 9'd0)
            threshold = 9'd0;
        if (basepri != 8'd0 && {1'b0, basepri} < threshold)
            threshold = {1'b0, basepri};
        if (faultmask)
            threshold = 9'd0;

        // PRIGROUP discards the indicated number of least-significant
        // subpriority bits when comparing group priority.
        group_mask = 8'hFF << (priority_group + 3'd1);
    end

    always @* begin
        best_exception = 9'd511;
        best_priority  = 8'hFF;
        best_external  = 1'b0;

        if (nmi_pending) begin
            best_exception = 9'd2;
            best_priority = 8'h00;
        end else begin
            if (hardfault_pending) begin
                best_exception = 9'd3;
                best_priority = 8'h00;
            end

            candidate_valid = svcall_pending &&
                ((svcall_priority & group_mask) < threshold);
            candidate_priority = svcall_priority;
            if (candidate_valid &&
                ((candidate_priority & group_mask) < best_priority)) begin
                best_exception = 9'd11;
                best_priority = candidate_priority & group_mask;
            end

            candidate_valid = pendsv_pending &&
                ((pendsv_priority & group_mask) < threshold);
            candidate_priority = pendsv_priority;
            if (candidate_valid &&
                ((candidate_priority & group_mask) <
                 (best_priority & group_mask))) begin
                best_exception = 9'd14;
                best_priority = candidate_priority & group_mask;
            end

            candidate_valid = systick_pending &&
                ((systick_priority & group_mask) < threshold);
            candidate_priority = systick_priority;
            if (candidate_valid &&
                ((candidate_priority & group_mask) <
                 (best_priority & group_mask))) begin
                best_exception = 9'd15;
                best_priority = candidate_priority & group_mask;
            end

            for (index = 0; index < 16; index = index + 1) begin
                candidate_priority =
                    irq_priority_flat[(index * 8) +: 8];
                candidate_valid = irq_pending[index] &&
                    irq_enabled[index] &&
                    ((candidate_priority & group_mask) < threshold);
                if (candidate_valid &&
                    ((candidate_priority & group_mask) <
                     (best_priority & group_mask))) begin
                    best_exception = index + 16;
                    best_priority = candidate_priority & group_mask;
                    best_external = 1'b1;
                end
            end
        end
    end

    always @* begin
        selected_valid = (best_exception != 9'd511);
        selected_exception = best_exception;
        selected_priority = best_priority;
        selected_is_external = best_external;
    end
endmodule

