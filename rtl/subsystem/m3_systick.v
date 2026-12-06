`timescale 1ns/1ps

// ARMv7-M SysTick timer with a 24-bit down counter.
//
// Register offsets are relative to the SysTick base (0xE000E010):
//   0x0: SYST_CSR
//   0x4: SYST_RVR
//   0x8: SYST_CVR
//   0xC: SYST_CALIB
module m3_systick (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        write_enable,
    input  wire [3:0]  register_offset,
    input  wire [31:0] write_data,
    input  wire [3:0]  write_strobes,
    output reg  [31:0] read_data,

    output wire        exception_pending,
    output wire [23:0] current_value
);
    reg        enable_q;
    reg        tick_interrupt_q;
    reg        clock_source_q;
    reg        count_flag_q;
    reg [23:0] reload_q;
    reg [23:0] current_q;
    reg [23:0] reload_pending_q;

    assign exception_pending = tick_interrupt_q && count_flag_q;
    assign current_value = current_q;

    // The calibration value is zero because this implementation exposes no
    // fixed reference-clock calibration metadata.
    always @* begin
        case (register_offset)
            4'h0: read_data = {15'b0, count_flag_q, 13'b0,
                               clock_source_q, tick_interrupt_q, enable_q};
            4'h4: read_data = {8'b0, reload_q};
            4'h8: read_data = {8'b0, current_q};
            4'hC: read_data = 32'b0;
            default: read_data = 32'b0;
        endcase
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            enable_q         <= 1'b0;
            tick_interrupt_q <= 1'b0;
            clock_source_q   <= 1'b0;
            count_flag_q     <= 1'b0;
            reload_q         <= 24'b0;
            current_q        <= 24'b0;
            reload_pending_q <= 24'b0;
        end else begin
            if (write_enable) begin
                case (register_offset)
                    4'h0: begin
                        if (write_strobes[0]) begin
                            enable_q         <= write_data[0];
                            tick_interrupt_q <= write_data[1];
                            clock_source_q   <= write_data[2];
                        end
                        if (write_strobes[3])
                            count_flag_q <= 1'b0;
                    end
                    4'h4: begin
                        if (write_strobes[0]) reload_q[7:0]   <= write_data[7:0];
                        if (write_strobes[1]) reload_q[15:8]  <= write_data[15:8];
                        if (write_strobes[2]) reload_q[23:16] <= write_data[23:16];
                        reload_pending_q <= {write_data[23:16],
                                             write_data[15:8],
                                             write_data[7:0]};
                    end
                    4'h8: begin
                        // Writes to CVR clear it and clear COUNTFLAG.
                        current_q    <= 24'b0;
                        count_flag_q <= 1'b0;
                    end
                    default: begin
                        reload_pending_q <= reload_pending_q;
                    end
                endcase
            end else begin
                reload_pending_q <= reload_q;
            end

            if (enable_q &&
                !(write_enable &&
                  ((register_offset == 4'h0) ||
                   (register_offset == 4'h8)))) begin
                if (current_q == 24'b0) begin
                    current_q    <= reload_q;
                    count_flag_q <= 1'b1;
                end else begin
                    current_q <= current_q - 24'd1;
                    if (current_q == 24'd1)
                        count_flag_q <= 1'b1;
                end
            end
        end
    end
endmodule

