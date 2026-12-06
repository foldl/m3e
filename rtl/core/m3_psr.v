`timescale 1ns/1ps

// Program status state for the educational Cortex-M3 core.
//
// APSR flags occupy xPSR[31:27], IPSR occupies xPSR[8:0], and EPSR IT/T
// state occupies xPSR[26:24] and xPSR[15:10]. Keeping one combined register
// makes exception stacking straightforward while still exposing readable
// flag, exception-number, and IT-state outputs.
module m3_psr (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        alu_flags_write,
    input  wire [4:0]  alu_flags_nzcvq,
    input  wire        msr_apsr_write,
    input  wire [31:0] msr_apsr_value,

    input  wire        it_write,
    input  wire [7:0]  it_value,
    input  wire        it_clear,

    input  wire        exception_entry,
    input  wire [8:0]  exception_number,
    input  wire        exception_thumb_state,
    input  wire        exception_return,
    input  wire [31:0] returned_xpsr,

    input  wire        thumb_clear,
    input  wire        debug_write,
    input  wire [31:0] debug_value,

    output wire        flag_n,
    output wire        flag_z,
    output wire        flag_c,
    output wire        flag_v,
    output wire        flag_q,
    output wire [8:0]  current_exception,
    output wire [7:0]  it_state,
    output wire        thumb_state,
    output wire [31:0] xpsr_value
);
    reg [31:0] xpsr_q;

    assign flag_n            = xpsr_q[31];
    assign flag_z            = xpsr_q[30];
    assign flag_c            = xpsr_q[29];
    assign flag_v            = xpsr_q[28];
    assign flag_q            = xpsr_q[27];
    assign current_exception = xpsr_q[8:0];
    assign it_state          = {xpsr_q[26:25], xpsr_q[15:10]};
    assign thumb_state       = xpsr_q[24];
    assign xpsr_value        = xpsr_q;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            // ARMv7-M resets into Thread mode, privileged, Thumb state.
            xpsr_q <= 32'h0100_0000;
        end else if (debug_write) begin
            // Debug state may write all architecturally defined xPSR bits,
            // including IT and T, while reserved bits remain RAZ/WI.
            xpsr_q <= (debug_value & 32'hF7FF_09FF) |
                      {debug_value[24], 31'b0};
        end else if (exception_return) begin
            // Only architecturally defined xPSR state is restored. Reserved
            // bits that software must treat as zero are forced to zero.
            xpsr_q <= returned_xpsr & 32'hF7FF_09FF;
            xpsr_q[24] <= returned_xpsr[24];
        end else if (exception_entry) begin
            xpsr_q[8:0]  <= exception_number;
            xpsr_q[15:10] <= 6'b0;
            xpsr_q[26:25] <= 2'b0;
            xpsr_q[24]   <= exception_thumb_state;
        end else begin
            if (alu_flags_write)
                xpsr_q[31:27] <= alu_flags_nzcvq;

            if (msr_apsr_write) begin
                xpsr_q[31] <= msr_apsr_value[31];
                xpsr_q[30] <= msr_apsr_value[30];
                xpsr_q[29] <= msr_apsr_value[29];
                xpsr_q[28] <= msr_apsr_value[28];
                xpsr_q[27] <= msr_apsr_value[27];
            end

            if (it_clear) begin
                xpsr_q[15:10] <= 6'b0;
                xpsr_q[26:25] <= 2'b0;
            end else if (it_write) begin
                xpsr_q[15:10] <= it_value[5:0];
                xpsr_q[26:25] <= it_value[7:6];
            end

            if (thumb_clear)
                xpsr_q[24] <= 1'b0;
        end
    end
endmodule

