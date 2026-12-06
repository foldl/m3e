`timescale 1ns/1ps

// Small NVIC subset with 16 external interrupts.
//
// The register offsets are relative to the NVIC base address (0xE000E100).
// This subset implements the enable, pending, active, and priority register
// groups used by typical bare-metal Cortex-M3 software.
module m3_nvic (
    input  wire         clk,
    input  wire         reset_n,

    input  wire [15:0]  irq,

    input  wire         write_enable,
    input  wire [11:0]  register_offset,
    input  wire [31:0]  write_data,
    input  wire [3:0]   write_strobes,
    output reg  [31:0]  read_data,

    input  wire         activate_enable,
    input  wire [3:0]   activate_index,
    input  wire         deactivate_enable,
    input  wire [3:0]   deactivate_index,

    output wire [15:0]  enabled_irq,
    output wire [15:0]  pending_irq,
    output wire [15:0]  active_irq,
    output wire [127:0] priority_flat
);
    reg [15:0]  enabled_q;
    reg [15:0]  pending_q;
    reg [15:0]  active_q;
    reg [7:0]   priority_q [0:15];

    integer index;
    integer byte_index;

    assign enabled_irq = enabled_q;
    assign pending_irq = pending_q;
    assign active_irq  = active_q;

    genvar priority_index;
    generate
        for (priority_index = 0; priority_index < 16;
             priority_index = priority_index + 1) begin : pack_priorities
            assign priority_flat[(priority_index * 8) +: 8] =
                priority_q[priority_index];
        end
    endgenerate

    // Register reads are combinational SCS-style reads. Reading the packed
    // priority vector keeps the sensitivity list compact and portable.
    always @* begin
        case (register_offset)
            12'h100: read_data = {16'b0, enabled_q};
            12'h200: read_data = {16'b0, pending_q};
            12'h300: read_data = {16'b0, active_q};
            12'h400: read_data = priority_flat[31:0];
            12'h404: read_data = priority_flat[63:32];
            12'h408: read_data = priority_flat[95:64];
            12'h40C: read_data = priority_flat[127:96];
            default: read_data = 32'b0;
        endcase
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            enabled_q      <= 16'b0;
            pending_q      <= 16'b0;
            active_q       <= 16'b0;
            for (index = 0; index < 16; index = index + 1)
                priority_q[index] <= 8'b0;
        end else begin
            // External interrupt lines are level-sensitive. Keeping an
            // asserted line pending means it is serviced again after return
            // if software has not caused the peripheral to deassert it.
            pending_q <= pending_q | irq;

            if (write_enable) begin
                for (index = 0; index < 16; index = index + 1) begin
                    case (register_offset)
                        12'h100: if (write_data[index]) enabled_q[index] <= 1'b1;
                        12'h180: if (write_data[index]) enabled_q[index] <= 1'b0;
                        12'h200: if (write_data[index]) pending_q[index] <= 1'b1;
                        12'h280: if (write_data[index]) pending_q[index] <= 1'b0;
                        default: begin
                            enabled_q[index] <= enabled_q[index];
                        end
                    endcase
                end

                // Priority registers are four bytes wide. Only the bytes
                // selected by the SCS write strobes are changed.
                if (register_offset >= 12'h400 && register_offset <= 12'h40F) begin
                    for (byte_index = 0; byte_index < 4; byte_index = byte_index + 1) begin
                        if (write_strobes[byte_index]) begin
                            priority_q[(register_offset[3:2] * 4) + byte_index]
                                <= write_data[(byte_index * 8) +: 8];
                        end
                    end
                end
            end

            // Activation and deactivation are driven by the exception
            // controller at architectural instruction boundaries.
            if (activate_enable) begin
                active_q[activate_index]  <= 1'b1;
                pending_q[activate_index] <= 1'b0;
            end
            if (deactivate_enable)
                active_q[deactivate_index] <= 1'b0;
        end
    end
endmodule

