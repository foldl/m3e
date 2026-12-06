`timescale 1ns/1ps

module tb_m3_alu;
    reg [31:0] operand_a;
    reg [31:0] operand_b;
    reg [4:0]  alu_operation;
    reg        invert_operand_a;
    reg        invert_operand_b;
    reg        carry_in;
    reg        shift_enable;
    reg [1:0]  shift_type;
    reg [5:0]  shift_amount;
    reg        shift_rrx;
    reg [4:0]  current_flags_nzcvq;

    wire [31:0] result;
    wire [31:0] shifted_value;
    wire        shifted_carry;
    wire [4:0]  flags_nzcvq;

    integer failure_count;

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

    m3_alu dut (
        .operand_a(operand_a),
        .operand_b(operand_b),
        .alu_operation(alu_operation),
        .invert_operand_a(invert_operand_a),
        .invert_operand_b(invert_operand_b),
        .carry_in(carry_in),
        .shift_enable(shift_enable),
        .shift_type(shift_type),
        .shift_amount(shift_amount),
        .shift_rrx(shift_rrx),
        .current_flags_nzcvq(current_flags_nzcvq),
        .result(result),
        .shifted_value(shifted_value),
        .shifted_carry(shifted_carry),
        .flags_nzcvq(flags_nzcvq)
    );

    task check_result;
        input [31:0] expected;
        input [255:0] label;
        begin
            if (result !== expected) begin
                $display("FAIL: %0s expected=%08x actual=%08x",
                         label, expected, result);
                failure_count = failure_count + 1;
            end
        end
    endtask

    task check_nzcv;
        input expected_n;
        input expected_z;
        input expected_c;
        input expected_v;
        input [255:0] label;
        begin
            if (flags_nzcvq[4:1] !==
                {expected_n, expected_z, expected_c, expected_v}) begin
                $display("FAIL: %0s expected flags=%b actual=%b",
                         label,
                         {expected_n, expected_z, expected_c, expected_v},
                         flags_nzcvq[4:1]);
                failure_count = failure_count + 1;
            end
        end
    endtask

    initial begin
        operand_a = 32'b0;
        operand_b = 32'b0;
        alu_operation = ALU_PASS;
        invert_operand_a = 1'b0;
        invert_operand_b = 1'b0;
        carry_in = 1'b0;
        shift_enable = 1'b0;
        shift_type = SHIFT_LSL;
        shift_amount = 6'd0;
        shift_rrx = 1'b0;
        current_flags_nzcvq = 5'b00110;
        failure_count = 0;
        #1;

        // Addition carry and signed overflow boundaries.
        operand_a = 32'hFFFF_FFFF;
        operand_b = 32'h0000_0001;
        alu_operation = ALU_ADD;
        #1;
        check_result(32'h0000_0000, "ADD wrap");
        check_nzcv(1'b0, 1'b1, 1'b1, 1'b0, "ADD carry flags");

        operand_a = 32'h7FFF_FFFF;
        operand_b = 32'h0000_0001;
        #1;
        check_result(32'h8000_0000, "ADD positive overflow");
        check_nzcv(1'b1, 1'b0, 1'b0, 1'b1, "ADD overflow flags");

        operand_a = 32'h8000_0000;
        operand_b = 32'h8000_0000;
        #1;
        check_result(32'h0000_0000, "ADD negative overflow");
        check_nzcv(1'b0, 1'b1, 1'b1, 1'b1, "ADD negative flags");

        // Add-with-carry must include the C input.
        operand_a = 32'hFFFF_FFFF;
        operand_b = 32'h0000_0000;
        alu_operation = ALU_ADC;
        carry_in = 1'b1;
        #1;
        check_result(32'h0000_0000, "ADC carry input");
        check_nzcv(1'b0, 1'b1, 1'b1, 1'b0, "ADC carry out");

        // Subtract and SBC carry/borrow conventions.
        operand_a = 32'h0000_0001;
        operand_b = 32'h0000_0002;
        alu_operation = ALU_SUB;
        carry_in = 1'b0;
        #1;
        check_result(32'hFFFF_FFFF, "SUB borrow");
        check_nzcv(1'b1, 1'b0, 1'b0, 1'b0, "SUB borrow flags");

        operand_a = 32'h0000_0000;
        operand_b = 32'h0000_0000;
        alu_operation = ALU_SBC;
        carry_in = 1'b0;
        #1;
        check_result(32'hFFFF_FFFF, "SBC borrow input");
        check_nzcv(1'b1, 1'b0, 1'b0, 1'b0, "SBC borrow flags");

        operand_a = 32'h8000_0000;
        operand_b = 32'h0000_0001;
        alu_operation = ALU_SUB;
        #1;
        check_result(32'h7FFF_FFFF, "SUB negative overflow");
        check_nzcv(1'b0, 1'b0, 1'b1, 1'b1, "SUB overflow flags");

        // Reverse subtraction uses operand_b - operand_a.
        operand_a = 32'h0000_0005;
        operand_b = 32'h0000_0001;
        alu_operation = ALU_RSB;
        #1;
        check_result(32'hFFFF_FFFC, "RSB result");

        // Logical operations and shared flag behavior.
        operand_a = 32'hF0F0_00FF;
        operand_b = 32'h0FF0_0F0F;
        alu_operation = ALU_AND;
        current_flags_nzcvq = 5'b00110;
        #1;
        check_result(32'h00F0_000F, "AND");
        check_nzcv(1'b0, 1'b0, 1'b1, 1'b1, "AND preserves C,V");

        alu_operation = ALU_ORR;
        #1;
        check_result(32'hFFF0_0FFF, "ORR");

        alu_operation = ALU_EOR;
        #1;
        check_result(32'hFF00_0FF0, "EOR");

        alu_operation = ALU_BIC;
        #1;
        check_result(32'hF000_00F0, "BIC");

        alu_operation = ALU_ORN;
        #1;
        check_result(32'hF0FF_F0FF, "ORN");

        operand_b = 32'h0000_0000;
        alu_operation = ALU_MVN;
        #1;
        check_result(32'hFFFF_FFFF, "MVN");

        // Shifts at all architectural boundary counts.
        operand_b = 32'h8000_0001;
        alu_operation = ALU_MOV;
        shift_enable = 1'b1;
        shift_type = SHIFT_LSL;
        shift_amount = 6'd0;
        carry_in = 1'b1;
        #1;
        check_result(32'h8000_0001, "LSL 0 result");
        if (shifted_carry !== 1'b1) begin
            $display("FAIL: LSL 0 carry");
            failure_count = failure_count + 1;
        end

        shift_amount = 6'd1;
        #1;
        check_result(32'h0000_0002, "LSL 1 result");
        if (shifted_carry !== 1'b1) begin
            $display("FAIL: LSL 1 carry");
            failure_count = failure_count + 1;
        end

        shift_amount = 6'd32;
        #1;
        check_result(32'h0000_0000, "LSL 32 result");
        if (shifted_carry !== 1'b1) begin
            $display("FAIL: LSL 32 carry");
            failure_count = failure_count + 1;
        end

        shift_amount = 6'd33;
        #1;
        check_result(32'h0000_0000, "LSL 33 result");
        if (shifted_carry !== 1'b0) begin
            $display("FAIL: LSL 33 carry");
            failure_count = failure_count + 1;
        end

        operand_b = 32'h8000_0001;
        shift_type = SHIFT_LSR;
        shift_amount = 6'd0;
        #1;
        check_result(32'h8000_0001, "LSR 0 result");
        if (shifted_carry !== 1'b1) begin
            $display("FAIL: LSR 0 carry");
            failure_count = failure_count + 1;
        end

        shift_amount = 6'd31;
        #1;
        check_result(32'h0000_0001, "LSR 31 result");
        if (shifted_carry !== 1'b0) begin
            $display("FAIL: LSR 31 carry");
            failure_count = failure_count + 1;
        end

        shift_amount = 6'd32;
        #1;
        check_result(32'h0000_0000, "LSR 32 result");
        if (shifted_carry !== 1'b1) begin
            $display("FAIL: LSR 32 carry");
            failure_count = failure_count + 1;
        end

        operand_b = 32'h8000_0001;
        shift_type = SHIFT_ASR;
        shift_amount = 6'd31;
        #1;
        check_result(32'hFFFF_FFFF, "ASR 31 result");
        if (shifted_carry !== 1'b0) begin
            $display("FAIL: ASR 31 carry");
            failure_count = failure_count + 1;
        end

        shift_amount = 6'd63;
        #1;
        check_result(32'hFFFF_FFFF, "ASR 63 result");
        if (shifted_carry !== 1'b1) begin
            $display("FAIL: ASR 63 carry");
            failure_count = failure_count + 1;
        end

        operand_b = 32'h1234_5678;
        shift_type = SHIFT_ROR;
        shift_amount = 6'd0;
        #1;
        check_result(32'h1234_5678, "ROR 0 result");

        shift_amount = 6'd8;
        #1;
        check_result(32'h7812_3456, "ROR 8 result");

        shift_amount = 6'd32;
        #1;
        check_result(32'h1234_5678, "ROR 32 result");

        shift_amount = 6'd0;
        shift_rrx = 1'b1;
        carry_in = 1'b1;
        #1;
        check_result(32'h891A_2B3C, "RRX result");
        if (shifted_carry !== 1'b0) begin
            $display("FAIL: RRX carry");
            failure_count = failure_count + 1;
        end

        // Explicit inverter controls support MVN/BIC/ORN integration.
        shift_enable = 1'b0;
        shift_rrx = 1'b0;
        operand_a = 32'h0000_00AA;
        operand_b = 32'h0000_0055;
        alu_operation = ALU_ORR;
        invert_operand_a = 1'b1;
        #1;
        check_result(32'hFFFF_FF55, "invert operand A");
        invert_operand_a = 1'b0;
        invert_operand_b = 1'b1;
        #1;
        check_result(32'hFFFF_FFAA, "invert operand B");

        if (failure_count == 0) begin
            $display("PASS: m3_alu");
            $finish;
        end else begin
            $display("FAIL: m3_alu had %0d error(s)", failure_count);
            $fatal(1, "m3_alu test failed.");
        end
    end
endmodule
