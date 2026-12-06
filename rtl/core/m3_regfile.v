`timescale 1ns/1ps

// Architectural register file for the educational Cortex-M3 core.
//
// R0-R12 and LR are backed by ordinary flops. R13 is a read/write alias for
// either SP_main or SP_process, selected by the current thread stack setting.
// R15 is not stored here: reads of R15 return the current architectural PC.
module m3_regfile (
    input  wire        clk,
    input  wire        reset_n,

    input  wire [3:0]  read_addr_a,
    input  wire [3:0]  read_addr_b,
    input  wire [3:0]  read_addr_c,
    input  wire [3:0]  read_addr_d,
    output reg  [31:0] read_data_a,
    output reg  [31:0] read_data_b,
    output reg  [31:0] read_data_c,
    output reg  [31:0] read_data_d,

    input  wire        write_enable,
    input  wire [3:0]  write_addr,
    input  wire [31:0] write_data,

    input  wire        use_process_sp,
    input  wire        sp_bank_override,
    input  wire        sp_bank_override_process,
    input  wire [31:0] pc_value,
    output wire [31:0] active_sp,
    output wire [31:0] sp_main,
    output wire [31:0] sp_process
);
    reg [31:0] r0_q;
    reg [31:0] r1_q;
    reg [31:0] r2_q;
    reg [31:0] r3_q;
    reg [31:0] r4_q;
    reg [31:0] r5_q;
    reg [31:0] r6_q;
    reg [31:0] r7_q;
    reg [31:0] r8_q;
    reg [31:0] r9_q;
    reg [31:0] r10_q;
    reg [31:0] r11_q;
    reg [31:0] r12_q;
    reg [31:0] lr_q;

    reg [31:0] sp_main_q;
    reg [31:0] sp_process_q;

    wire selected_sp_is_process =
        sp_bank_override ? sp_bank_override_process : use_process_sp;

    assign active_sp = selected_sp_is_process ? sp_process_q : sp_main_q;
    assign sp_main = sp_main_q;
    assign sp_process = sp_process_q;

    // Read multiplexers use registered values. A same-cycle load result is
    // forwarded by the pipeline, not hidden inside this module.
    always @* begin
        case (read_addr_a)
            4'd0:    read_data_a = r0_q;
            4'd1:    read_data_a = r1_q;
            4'd2:    read_data_a = r2_q;
            4'd3:    read_data_a = r3_q;
            4'd4:    read_data_a = r4_q;
            4'd5:    read_data_a = r5_q;
            4'd6:    read_data_a = r6_q;
            4'd7:    read_data_a = r7_q;
            4'd8:    read_data_a = r8_q;
            4'd9:    read_data_a = r9_q;
            4'd10:   read_data_a = r10_q;
            4'd11:   read_data_a = r11_q;
            4'd12:   read_data_a = r12_q;
            4'd13:   read_data_a = active_sp;
            4'd14:   read_data_a = lr_q;
            default: read_data_a = pc_value;
        endcase
    end

    always @* begin
        case (read_addr_b)
            4'd0:    read_data_b = r0_q;
            4'd1:    read_data_b = r1_q;
            4'd2:    read_data_b = r2_q;
            4'd3:    read_data_b = r3_q;
            4'd4:    read_data_b = r4_q;
            4'd5:    read_data_b = r5_q;
            4'd6:    read_data_b = r6_q;
            4'd7:    read_data_b = r7_q;
            4'd8:    read_data_b = r8_q;
            4'd9:    read_data_b = r9_q;
            4'd10:   read_data_b = r10_q;
            4'd11:   read_data_b = r11_q;
            4'd12:   read_data_b = r12_q;
            4'd13:   read_data_b = active_sp;
            4'd14:   read_data_b = lr_q;
            default: read_data_b = pc_value;
        endcase
    end

    always @* begin
        case (read_addr_c)
            4'd0:    read_data_c = r0_q;
            4'd1:    read_data_c = r1_q;
            4'd2:    read_data_c = r2_q;
            4'd3:    read_data_c = r3_q;
            4'd4:    read_data_c = r4_q;
            4'd5:    read_data_c = r5_q;
            4'd6:    read_data_c = r6_q;
            4'd7:    read_data_c = r7_q;
            4'd8:    read_data_c = r8_q;
            4'd9:    read_data_c = r9_q;
            4'd10:   read_data_c = r10_q;
            4'd11:   read_data_c = r11_q;
            4'd12:   read_data_c = r12_q;
            4'd13:   read_data_c = active_sp;
            4'd14:   read_data_c = lr_q;
            default: read_data_c = pc_value;
        endcase
    end

    always @* begin
        case (read_addr_d)
            4'd0:    read_data_d = r0_q;
            4'd1:    read_data_d = r1_q;
            4'd2:    read_data_d = r2_q;
            4'd3:    read_data_d = r3_q;
            4'd4:    read_data_d = r4_q;
            4'd5:    read_data_d = r5_q;
            4'd6:    read_data_d = r6_q;
            4'd7:    read_data_d = r7_q;
            4'd8:    read_data_d = r8_q;
            4'd9:    read_data_d = r9_q;
            4'd10:   read_data_d = r10_q;
            4'd11:   read_data_d = r11_q;
            4'd12:   read_data_d = r12_q;
            4'd13:   read_data_d = active_sp;
            4'd14:   read_data_d = lr_q;
            default: read_data_d = pc_value;
        endcase
    end

    // SP ignores writes to bits [1:0], exactly as required by ARMv7-M.
    // PC writes are handled by the pipeline's branch redirect path because
    // they also flush fetched instructions and apply Thumb state checks.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            r0_q          <= 32'b0;
            r1_q          <= 32'b0;
            r2_q          <= 32'b0;
            r3_q          <= 32'b0;
            r4_q          <= 32'b0;
            r5_q          <= 32'b0;
            r6_q          <= 32'b0;
            r7_q          <= 32'b0;
            r8_q          <= 32'b0;
            r9_q          <= 32'b0;
            r10_q         <= 32'b0;
            r11_q         <= 32'b0;
            r12_q         <= 32'b0;
            lr_q          <= 32'b0;
            sp_main_q     <= 32'b0;
            sp_process_q  <= 32'b0;
        end else if (write_enable) begin
            case (write_addr)
                4'd0:  r0_q  <= write_data;
                4'd1:  r1_q  <= write_data;
                4'd2:  r2_q  <= write_data;
                4'd3:  r3_q  <= write_data;
                4'd4:  r4_q  <= write_data;
                4'd5:  r5_q  <= write_data;
                4'd6:  r6_q  <= write_data;
                4'd7:  r7_q  <= write_data;
                4'd8:  r8_q  <= write_data;
                4'd9:  r9_q  <= write_data;
                4'd10: r10_q <= write_data;
                4'd11: r11_q <= write_data;
                4'd12: r12_q <= write_data;
                4'd13: begin
                    if (selected_sp_is_process)
                        sp_process_q <= {write_data[31:2], 2'b00};
                    else
                        sp_main_q <= {write_data[31:2], 2'b00};
                end
                4'd14: lr_q <= write_data;
                // R15 writes are intentionally ignored here.
                default: begin
                    r0_q <= r0_q;
                end
            endcase
        end
    end
endmodule

