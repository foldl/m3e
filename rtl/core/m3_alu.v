`timescale 1ns/1ps

// Scalar arithmetic, logic, and barrel-shift unit.
//
// The core presents already selected operands, but operand inversion remains
// explicit so MVN, BIC, and ORN can share the ordinary logical paths. Flag
// outputs are always defined. The caller decides whether an instruction writes
// them back by asserting m3_psr.alu_flags_write.
module m3_alu (
    input  wire [31:0] operand_a,
    input  wire [31:0] operand_b,
    input  wire [4:0]  alu_operation,

    input  wire        invert_operand_a,
    input  wire        invert_operand_b,
    input  wire        carry_in,

    input  wire        shift_enable,
    input  wire [1:0]  shift_type,
    input  wire [5:0]  shift_amount,
    input  wire        shift_rrx,

    input  wire [4:0]  current_flags_nzcvq,

    output reg  [31:0] result,
    output reg  [31:0] shifted_value,
    output reg         shifted_carry,
    output reg  [4:0]  flags_nzcvq
);
    // Operation IDs are intentionally stable and documented for integration.
    localparam [4:0] ALU_ADD = 5'd0;
    localparam [4:0] ALU_SUB = 5'd1;
    localparam [4:0] ALU_ADC = 5'd2;
    localparam [4:0] ALU_SBC = 5'd3;
    localparam [4:0] ALU_RSB = 5'd4;
    localparam [4:0] ALU_AND = 5'd5;
    localparam [4:0] ALU_ORR = 5'd6;
    localparam [4:0] ALU_EOR = 5'd7;
    localparam [4:0] ALU_MOV = 5'd8;
    localparam [4:0] ALU_MVN = 5'd9;
    localparam [4:0] ALU_CMP = 5'd10;
    localparam [4:0] ALU_CMN = 5'd11;
    localparam [4:0] ALU_TST = 5'd12;
    localparam [4:0] ALU_BIC = 5'd13;
    localparam [4:0] ALU_ORN = 5'd14;
    localparam [4:0] ALU_PASS = 5'd15;

    localparam [1:0] SHIFT_LSL = 2'd0;
    localparam [1:0] SHIFT_LSR = 2'd1;
    localparam [1:0] SHIFT_ASR = 2'd2;
    localparam [1:0] SHIFT_ROR = 2'd3;

    reg [31:0] effective_operand_a;
    reg [31:0] pre_shift_operand_b;
    reg [32:0] arithmetic_sum;
    reg [31:0] logical_result;
    reg        arithmetic_operation;
    reg        logical_operation;
    reg        use_carry_in;
    reg        overflow_bit;
    reg [31:0] ror_shifted;
    reg [4:0]  ror_amount;

    always @* begin
        effective_operand_a = invert_operand_a ? ~operand_a : operand_a;
        pre_shift_operand_b = invert_operand_b ? ~operand_b : operand_b;
    end

    always @* begin
        shifted_value = pre_shift_operand_b;
        shifted_carry = 1'b0;

        if (!shift_enable) begin
            shifted_carry = carry_in;
        end else if (shift_rrx) begin
            shifted_value = {carry_in, pre_shift_operand_b[31:1]};
            shifted_carry = pre_shift_operand_b[0];
        end else begin
            case (shift_type)
                SHIFT_LSL: begin
                    if (shift_amount == 6'd0) begin
                        shifted_value = pre_shift_operand_b;
                        shifted_carry = carry_in;
                    end else if (shift_amount < 6'd32) begin
                        shifted_value = pre_shift_operand_b << shift_amount[4:0];
                        shifted_carry = pre_shift_operand_b[32 - shift_amount];
                    end else begin
                        shifted_value = 32'b0;
                        shifted_carry = (shift_amount == 6'd32)
                                      ? pre_shift_operand_b[0]
                                      : 1'b0;
                    end
                end

                SHIFT_LSR: begin
                    if (shift_amount == 6'd0) begin
                        shifted_value = pre_shift_operand_b;
                        shifted_carry = carry_in;
                    end else if (shift_amount < 6'd32) begin
                        shifted_value = pre_shift_operand_b >> shift_amount[4:0];
                        shifted_carry = pre_shift_operand_b[shift_amount - 1'b1];
                    end else begin
                        shifted_value = 32'b0;
                        shifted_carry = (shift_amount == 6'd32)
                                      ? pre_shift_operand_b[31]
                                      : 1'b0;
                    end
                end

                SHIFT_ASR: begin
                    if (shift_amount == 6'd0) begin
                        shifted_value = pre_shift_operand_b;
                        shifted_carry = carry_in;
                    end else if (shift_amount < 6'd32) begin
                        shifted_value =
                            $signed(pre_shift_operand_b) >>> shift_amount[4:0];
                        shifted_carry =
                            pre_shift_operand_b[shift_amount - 1'b1];
                    end else begin
                        shifted_value = {32{pre_shift_operand_b[31]}};
                        shifted_carry = pre_shift_operand_b[31];
                    end
                end

                default: begin
                    ror_amount = shift_amount[4:0];
                    if (ror_amount == 5'd0) begin
                        shifted_value = pre_shift_operand_b;
                        shifted_carry = (shift_amount == 6'd0)
                                      ? carry_in
                                      : pre_shift_operand_b[31];
                    end else begin
                        ror_shifted = (pre_shift_operand_b >> ror_amount) |
                                      (pre_shift_operand_b <<
                                       (6'd32 - ror_amount));
                        shifted_value = ror_shifted;
                        shifted_carry =
                            pre_shift_operand_b[ror_amount - 1'b1];
                    end
                end
            endcase
        end
    end

    always @* begin
        arithmetic_operation = 1'b0;
        logical_operation = 1'b1;
        use_carry_in = 1'b0;
        arithmetic_sum = 33'b0;
        logical_result = 32'b0;
        overflow_bit = 1'b0;
        result = 32'b0;
        flags_nzcvq = current_flags_nzcvq;

        case (alu_operation)
            ALU_ADD, ALU_ADC, ALU_CMN: begin
                arithmetic_operation = 1'b1;
                logical_operation = 1'b0;
                use_carry_in = (alu_operation == ALU_ADC);
                arithmetic_sum = {1'b0, effective_operand_a} +
                                 {1'b0, shifted_value} +
                                 {{32{1'b0}}, use_carry_in};
                result = arithmetic_sum[31:0];
                overflow_bit =
                    (~effective_operand_a[31] & ~shifted_value[31] &
                     result[31]) |
                    (effective_operand_a[31] & shifted_value[31] &
                     ~result[31]);
            end

            ALU_SUB, ALU_SBC, ALU_CMP: begin
                arithmetic_operation = 1'b1;
                logical_operation = 1'b0;
                use_carry_in = (alu_operation != ALU_SBC) |
                               carry_in;
                arithmetic_sum = {1'b0, effective_operand_a} +
                                 {1'b0, ~shifted_value} +
                                 {{32{1'b0}}, use_carry_in};
                result = arithmetic_sum[31:0];
                overflow_bit =
                    (effective_operand_a[31] != shifted_value[31]) &
                    (effective_operand_a[31] != result[31]);
            end

            ALU_RSB: begin
                arithmetic_operation = 1'b1;
                logical_operation = 1'b0;
                use_carry_in = 1'b1;
                arithmetic_sum = {1'b0, shifted_value} +
                                 {1'b0, ~effective_operand_a} +
                                 33'd1;
                result = arithmetic_sum[31:0];
                overflow_bit =
                    (shifted_value[31] != effective_operand_a[31]) &
                    (shifted_value[31] != result[31]);
            end

            ALU_AND, ALU_TST: begin
                logical_result = effective_operand_a & shifted_value;
                result = logical_result;
            end

            ALU_ORR: begin
                logical_result = effective_operand_a | shifted_value;
                result = logical_result;
            end

            ALU_EOR: begin
                logical_result = effective_operand_a ^ shifted_value;
                result = logical_result;
            end

            ALU_BIC: begin
                logical_result = effective_operand_a & ~shifted_value;
                result = logical_result;
            end

            ALU_ORN: begin
                logical_result = effective_operand_a | ~shifted_value;
                result = logical_result;
            end

            ALU_MOV: begin
                result = shifted_value;
            end

            ALU_MVN: begin
                result = ~shifted_value;
            end

            ALU_PASS: begin
                result = shifted_value;
                arithmetic_operation = 1'b0;
                logical_operation = 1'b0;
            end

            default: begin
                result = shifted_value;
                arithmetic_operation = 1'b0;
                logical_operation = 1'b0;
            end
        endcase

        // N and Z are common to all flag-setting operations. C and V differ:
        // arithmetic gets the adder carry/overflow, while a logical operation
        // takes C from a nonzero shift and preserves V.
        // Packing matches xPSR[31:27]: {N, Z, C, V, Q}.
        flags_nzcvq[0] = current_flags_nzcvq[0];
        if (arithmetic_operation) begin
            flags_nzcvq[4] = result[31];
            flags_nzcvq[3] = (result == 32'b0);
            flags_nzcvq[2] = arithmetic_sum[32];
            flags_nzcvq[1] = overflow_bit;
        end else if (logical_operation) begin
            flags_nzcvq[4] = result[31];
            flags_nzcvq[3] = (result == 32'b0);
            flags_nzcvq[2] = shift_enable
                           ? shifted_carry
                           : current_flags_nzcvq[2];
            flags_nzcvq[1] = current_flags_nzcvq[1];
        end
    end
endmodule
