`include "cortex_m3_defs.vh"
`timescale 1ns/1ps

// Combinational Thumb/Thumb-2 decoder.
//
// The decoder never reads architectural registers. It converts the two
// instruction halfwords into a stable set of semantic fields. Execution logic
// can therefore focus on timing and state updates instead of encoding tables.
module m3_decoder (
    input  wire [15:0] instr_hw1,
    input  wire [15:0] instr_hw2,

    output reg  [1:0]  instr_len,
    output reg         is_32bit,
    output reg  [5:0]  op_group,
    output reg  [7:0]  sub_op,
    output reg         illegal,
    output reg         unpredictable,
    output reg         unsupported,

    output reg  [3:0]  rd,
    output reg  [3:0]  rn,
    output reg  [3:0]  rm,
    output reg  [3:0]  rs,
    output reg  [3:0]  ra,
    output reg  [3:0]  rt2,
    output reg  [15:0] reglist,

    output reg  [31:0] imm32,
    output reg         imm_valid,
    output reg         add_offset,
    output reg  [1:0]  shift_type,
    output reg  [5:0]  shift_amount,
    output reg         shift_by_reg,
    output reg         setflags,
    output reg         invert_operand_a,
    output reg         invert_operand_b,
    output reg         reg_write,
    output reg         offset_is_register,

    output reg  [3:0]  condition,
    output reg         condition_valid,
    output reg  [2:0]  branch_kind,
    output reg         branch_link,
    output reg         branch_exchange,
    output reg         branch_table_halfword,

    output reg         is_load,
    output reg         is_store,
    output reg         is_multiple,
    output reg         is_dual,
    output reg         is_exclusive,
    output reg         mem_unprivileged,
    output reg         mem_signed,
    output reg  [1:0]  mem_size,
    output reg  [1:0]  address_mode,
    output reg         pre_index,
    output reg         post_index,
    output reg         writeback,
    output reg         literal_base,

    output reg  [7:0]  system_operation,
    output reg  [7:0]  special_register,
    output reg  [3:0]  barrier_option,

    output reg  [3:0]  it_mask,
    output reg  [3:0]  it_first_condition,

    output reg  [4:0]  bitfield_lsb,
    output reg  [4:0]  bitfield_width,
    output reg         multiply_signed,
    output reg         multiply_accumulate,
    output reg         saturate_unsigned,
    output reg         result_is_64bit
);

    // Detailed sub-operation IDs. The primary operation group remains broad;
    // this field distinguishes instructions with the same datapath shape.
    localparam [7:0] SUB_NONE       = 8'h00;
    localparam [7:0] SUB_MOV_REG    = 8'h01;
    localparam [7:0] SUB_MOV_IMM    = 8'h02;
    localparam [7:0] SUB_MVN        = 8'h03;
    localparam [7:0] SUB_MOV_SHIFT  = 8'h04;
    localparam [7:0] SUB_RRX        = 8'h05;
    localparam [7:0] SUB_SXTB       = 8'h06;
    localparam [7:0] SUB_SXTH       = 8'h07;
    localparam [7:0] SUB_UXTB       = 8'h08;
    localparam [7:0] SUB_UXTH       = 8'h09;
    localparam [7:0] SUB_REV        = 8'h0A;
    localparam [7:0] SUB_REV16      = 8'h0B;
    localparam [7:0] SUB_REVSH      = 8'h0C;
    localparam [7:0] SUB_RBIT       = 8'h0D;
    localparam [7:0] SUB_CLZ        = 8'h0E;
    localparam [7:0] SUB_BFC        = 8'h0F;
    localparam [7:0] SUB_BFI        = 8'h10;
    localparam [7:0] SUB_SBFX       = 8'h11;
    localparam [7:0] SUB_UBFX       = 8'h12;
    localparam [7:0] SUB_SSAT       = 8'h13;
    localparam [7:0] SUB_USAT       = 8'h14;
    localparam [7:0] SUB_MLA        = 8'h15;
    localparam [7:0] SUB_MLS        = 8'h16;
    localparam [7:0] SUB_MOVW       = 8'h17;
    localparam [7:0] SUB_MOVT       = 8'h18;
    localparam [7:0] SUB_ADR        = 8'h19;
    localparam [7:0] SUB_PUSH       = 8'h1A;
    localparam [7:0] SUB_POP        = 8'h1B;
    localparam [7:0] SUB_LDM        = 8'h1C;
    localparam [7:0] SUB_STM        = 8'h1D;
    localparam [7:0] SUB_LDRD       = 8'h1E;
    localparam [7:0] SUB_STRD       = 8'h1F;
    localparam [7:0] SUB_TBB        = 8'h20;
    localparam [7:0] SUB_TBH        = 8'h21;
    localparam [7:0] SUB_SMULL      = 8'h22;
    localparam [7:0] SUB_UMULL      = 8'h23;
    localparam [7:0] SUB_SMLAL      = 8'h24;
    localparam [7:0] SUB_UMLAL      = 8'h25;
    localparam [7:0] SUB_CMN        = 8'h26;
    localparam [7:0] SUB_TEQ        = 8'h27;

    // Branch classes.
    localparam [2:0] BR_NONE        = 3'd0;
    localparam [2:0] BR_DIRECT      = 3'd1;
    localparam [2:0] BR_CONDITIONAL = 3'd2;
    localparam [2:0] BR_CBZ         = 3'd3;
    localparam [2:0] BR_CBNZ        = 3'd4;
    localparam [2:0] BR_REGISTER    = 3'd5;
    localparam [2:0] BR_TABLE       = 3'd6;

    // System operation IDs interpreted by m3_psr / exception control.
    localparam [7:0] SYS_NONE       = 8'h00;
    localparam [7:0] SYS_SVC        = 8'h01;
    localparam [7:0] SYS_BKPT       = 8'h02;
    localparam [7:0] SYS_MRS        = 8'h03;
    localparam [7:0] SYS_MSR        = 8'h04;
    localparam [7:0] SYS_CPS        = 8'h05;
    localparam [7:0] SYS_NOP        = 8'h06;
    localparam [7:0] SYS_YIELD      = 8'h07;
    localparam [7:0] SYS_WFE        = 8'h08;
    localparam [7:0] SYS_WFI        = 8'h09;
    localparam [7:0] SYS_SEV        = 8'h0A;
    localparam [7:0] SYS_DSB        = 8'h0B;
    localparam [7:0] SYS_DMB        = 8'h0C;
    localparam [7:0] SYS_ISB        = 8'h0D;
    localparam [7:0] SYS_CLREX      = 8'h0E;
    localparam [7:0] SYS_UDF        = 8'h0F;

    // Address modes for multiple-register transfers.
    localparam [1:0] ADDR_INCREMENT_AFTER  = 2'd0;
    localparam [1:0] ADDR_DECREMENT_BEFORE = 2'd1;

    function [31:0] sign_extend_8;
        input [7:0] value;
        begin
            sign_extend_8 = {{24{value[7]}}, value};
        end
    endfunction

    function [31:0] sign_extend_11;
        input [10:0] value;
        begin
            sign_extend_11 = {{21{value[10]}}, value};
        end
    endfunction

    // ThumbExpandImm_C from ARMv7-M A5.3.2. Carry-out is intentionally not
    // returned here; the ALU derives flag carry from the selected operation.
    function [31:0] thumb_expand_imm;
        input [11:0] imm12;
        reg [31:0] unrotated;
        reg [4:0]  rotate_count;
        integer    bit_index;
        begin
            if (imm12[11:10] == 2'b00) begin
                case (imm12[9:8])
                    2'b00: thumb_expand_imm = {24'b0, imm12[7:0]};
                    2'b01: thumb_expand_imm = {8'b0, imm12[7:0],
                                              8'b0, imm12[7:0]};
                    2'b10: thumb_expand_imm = {imm12[7:0], 8'b0,
                                              imm12[7:0], 8'b0};
                    default: thumb_expand_imm = {imm12[7:0], imm12[7:0],
                                                imm12[7:0], imm12[7:0]};
                endcase
            end else begin
                // A one-bit is inserted at bit 7, then the byte is rotated
                // right by twice the encoded rotate count.
                unrotated = {24'b0, 1'b1, imm12[6:0]};
                rotate_count = imm12[11:7];
                thumb_expand_imm = 32'b0;
                for (bit_index = 0; bit_index < 32; bit_index = bit_index + 1) begin
                    thumb_expand_imm[bit_index] =
                        unrotated[(bit_index + rotate_count) % 32];
                end
            end
        end
    endfunction

    always @* begin
        // Defaults make every output defined even for malformed halfwords.
        instr_len = 2'd1;
        is_32bit = 1'b0;
        op_group = `M3_OP_UNDEFINED;
        sub_op = SUB_NONE;
        illegal = 1'b0;
        unpredictable = 1'b0;
        unsupported = 1'b0;

        rd = 4'd0;
        rn = 4'd0;
        rm = 4'd0;
        rs = 4'd0;
        ra = 4'd0;
        rt2 = 4'd0;
        reglist = 16'd0;

        imm32 = 32'd0;
        imm_valid = 1'b0;
        add_offset = 1'b1;
        shift_type = 2'd0;
        shift_amount = 6'd0;
        shift_by_reg = 1'b0;
        setflags = 1'b0;
        invert_operand_a = 1'b0;
        invert_operand_b = 1'b0;
        reg_write = 1'b0;
        offset_is_register = 1'b0;

        condition = `M3_COND_AL;
        condition_valid = 1'b0;
        branch_kind = BR_NONE;
        branch_link = 1'b0;
        branch_exchange = 1'b0;
        branch_table_halfword = 1'b0;

        is_load = 1'b0;
        is_store = 1'b0;
        is_multiple = 1'b0;
        is_dual = 1'b0;
        is_exclusive = 1'b0;
        mem_unprivileged = 1'b0;
        mem_signed = 1'b0;
        mem_size = `M3_SIZE_WORD;
        address_mode = ADDR_INCREMENT_AFTER;
        pre_index = 1'b1;
        post_index = 1'b0;
        writeback = 1'b0;
        literal_base = 1'b0;

        system_operation = SYS_NONE;
        special_register = 8'd0;
        barrier_option = 4'd0;
        it_mask = 4'd0;
        it_first_condition = `M3_COND_AL;

        bitfield_lsb = 5'd0;
        bitfield_width = 5'd0;
        multiply_signed = 1'b0;
        multiply_accumulate = 1'b0;
        saturate_unsigned = 1'b0;
        result_is_64bit = 1'b0;

        // A first halfword in 11101/11110/11111 starts a Thumb-2 instruction.
        if ((instr_hw1[15:11] == 5'b11101) ||
            (instr_hw1[15:11] == 5'b11110) ||
            (instr_hw1[15:11] == 5'b11111)) begin
            instr_len = 2'd2;
            is_32bit = 1'b1;

            // -----------------------------------------------------------------
            // Data processing with a modified immediate.
            // First halfword: 11110 i 0 op Rn 0
            // Second halfword: 0 imm3 Rd imm8
            // -----------------------------------------------------------------
            if ((instr_hw1[15:11] == 5'b11110) &&
                (instr_hw1[9] == 1'b0) && (instr_hw2[15] == 1'b0)) begin
                rn = instr_hw1[3:0];
                rd = instr_hw2[11:8];
                setflags = instr_hw2[4];
                imm_valid = 1'b1;
                imm32 = thumb_expand_imm(
                    {instr_hw1[10], instr_hw2[14:12], instr_hw2[7:0]});

                case (instr_hw1[8:5])
                    4'h0: begin
                        if (rd == 4'hF) begin
                            op_group = `M3_OP_TST;
                            setflags = 1'b1;
                        end else begin
                            op_group = `M3_OP_AND;
                        end
                    end
                    4'h1: begin
                        op_group = `M3_OP_AND; // BIC maps to AND with ~imm.
                        invert_operand_b = 1'b1;
                    end
                    4'h2: begin
                        op_group = `M3_OP_ORR;
                        if (rn == 4'hF) begin
                            op_group = `M3_OP_MOV;
                            sub_op = SUB_MOV_IMM;
                        end
                    end
                    4'h3: begin
                        op_group = `M3_OP_ORR; // ORN maps to ORR with ~imm.
                        invert_operand_b = 1'b1;
                        if (rn == 4'hF) begin
                            op_group = `M3_OP_MOV;
                            sub_op = SUB_MVN;
                            invert_operand_b = 1'b0;
                            invert_operand_a = 1'b1;
                        end
                    end
                    4'h4: begin
                        if (rd == 4'hF) begin
                            op_group = `M3_OP_EOR; // TEQ is compare-only EOR.
                            setflags = 1'b1;
                            sub_op = SUB_TEQ;
                        end else begin
                            op_group = `M3_OP_EOR;
                        end
                    end
                    4'h8: begin
                        if (rd == 4'hF) begin
                            op_group = `M3_OP_ADD; // CMN is compare-only ADD.
                            setflags = 1'b1;
                            sub_op = SUB_CMN;
                        end else begin
                            op_group = `M3_OP_ADD;
                        end
                    end
                    4'hA: op_group = `M3_OP_ADC;
                    4'hB: op_group = `M3_OP_SBC;
                    4'hD: begin
                        if (rd == 4'hF) begin
                            op_group = `M3_OP_CMP;
                            setflags = 1'b1;
                        end else begin
                            op_group = `M3_OP_SUB;
                        end
                    end
                    4'hE: op_group = `M3_OP_RSB;
                    default: illegal = 1'b1;
                endcase

            // -----------------------------------------------------------------
            // Data processing with a plain binary immediate.
            // First halfword: 11110 i 1 op Rn
            // -----------------------------------------------------------------
            end else if ((instr_hw1[15:11] == 5'b11110) &&
                         (instr_hw1[9] == 1'b1) && (instr_hw2[15] == 1'b0)) begin
                rn = instr_hw1[3:0];
                rd = instr_hw2[11:8];
                imm_valid = 1'b1;

                case (instr_hw1[8:4])
                    5'b00000: begin
                        if (rn == 4'hF) begin
                            op_group = `M3_OP_ADD;
                            sub_op = SUB_ADR;
                            imm32 = {20'b0, instr_hw1[10],
                                     instr_hw2[14:12], instr_hw2[7:0]};
                        end else begin
                            op_group = `M3_OP_ADD;
                            imm32 = {20'b0, instr_hw1[10],
                                     instr_hw2[14:12], instr_hw2[7:0]};
                        end
                    end
                    5'b00100: begin
                        op_group = `M3_OP_MOV;
                        sub_op = SUB_MOVW;
                        imm32 = {16'b0, instr_hw1[3:0], instr_hw1[10],
                                 instr_hw2[14:12], instr_hw2[7:0]};
                    end
                    5'b01010: begin
                        if (rn == 4'hF) begin
                            op_group = `M3_OP_ADD;
                            sub_op = SUB_ADR;
                        end else begin
                            op_group = `M3_OP_SUB;
                        end
                        imm32 = {20'b0, instr_hw1[10],
                                 instr_hw2[14:12], instr_hw2[7:0]};
                    end
                    5'b01100: begin
                        op_group = `M3_OP_MOV;
                        sub_op = SUB_MOVT;
                        // MOVT preserves the low halfword of Rd.
                        rn = rd;
                        imm32 = {16'b0, instr_hw1[3:0], instr_hw1[10],
                                 instr_hw2[14:12], instr_hw2[7:0]};
                    end
                    5'b10000: begin
                        op_group = `M3_OP_MOV;
                        sub_op = SUB_SSAT;
                        bitfield_width = {instr_hw2[14:12], instr_hw2[7:6]} + 5'd1;
                        shift_amount = {5'b0, instr_hw2[4]};
                    end
                    5'b10100: begin
                        op_group = `M3_OP_MOV;
                        sub_op = SUB_SBFX;
                        bitfield_lsb = {instr_hw2[14:12], instr_hw2[7:6]};
                        bitfield_width = instr_hw2[4:0] + 5'd1;
                    end
                    5'b10110: begin
                        op_group = `M3_OP_MOV;
                        bitfield_lsb = {instr_hw2[14:12], instr_hw2[7:6]};
                        bitfield_width = instr_hw2[4:0] + 5'd1;
                        if (rn == 4'hF) begin
                            sub_op = SUB_BFC;
                        end else begin
                            sub_op = SUB_BFI;
                        end
                    end
                    5'b11000: begin
                        op_group = `M3_OP_MOV;
                        sub_op = SUB_USAT;
                        saturate_unsigned = 1'b1;
                        bitfield_width = {instr_hw2[14:12], instr_hw2[7:6]} + 5'd1;
                        shift_amount = {5'b0, instr_hw2[4]};
                    end
                    5'b11100: begin
                        op_group = `M3_OP_MOV;
                        sub_op = SUB_UBFX;
                        bitfield_lsb = {instr_hw2[14:12], instr_hw2[7:6]};
                        bitfield_width = instr_hw2[4:0] + 5'd1;
                    end
                    default: illegal = 1'b1;
                endcase

            // -----------------------------------------------------------------
            // 32-bit branches and miscellaneous control.
            // -----------------------------------------------------------------
            end else if ((instr_hw1[15:11] == 5'b11110) &&
                         (instr_hw2[15] == 1'b1)) begin
                if (instr_hw1 == 16'hF3EF) begin
                    // MRS <Rd>, <spec_reg>.
                    op_group = `M3_OP_SYSTEM;
                    system_operation = SYS_MRS;
                    rn = 4'hF;
                    rd = instr_hw2[11:8];
                    special_register = instr_hw2[7:0];
                end else if (instr_hw1[15:4] == 12'hF38) begin
                    // MSR <spec_reg>, <Rn>.
                    op_group = `M3_OP_SYSTEM;
                    system_operation = SYS_MSR;
                    rn = instr_hw1[3:0];
                    special_register = instr_hw2[7:0];
                end else if (instr_hw1 == 16'hF3AF) begin
                    // Hints use one shared encoding space.
                    op_group = `M3_OP_NOP;
                    system_operation = SYS_NOP;
                    case (instr_hw2[7:0])
                        8'h01: begin
                            system_operation = SYS_YIELD;
                        end
                        8'h02: begin
                            system_operation = SYS_WFE;
                        end
                        8'h03: begin
                            system_operation = SYS_WFI;
                        end
                        8'h04: begin
                            system_operation = SYS_SEV;
                        end
                        default: begin
                            // Unallocated hints behave as NOP but are reserved.
                            if (instr_hw2[7:0] != 8'h00) begin
                                unpredictable = 1'b1;
                            end
                        end
                    endcase
                end else if ((instr_hw1 == 16'hF3BF) &&
                             (instr_hw2[15:8] == 8'h8F)) begin
                    op_group = `M3_OP_SYSTEM;
                    barrier_option = instr_hw2[3:0];
                    case (instr_hw2[7:4])
                        4'h2: system_operation = SYS_CLREX;
                        4'h4: system_operation = SYS_DSB;
                        4'h5: system_operation = SYS_DMB;
                        4'h6: system_operation = SYS_ISB;
                        default: illegal = 1'b1;
                    endcase
                end else if (instr_hw2[15:14] == 2'b10) begin
                    op_group = `M3_OP_BRANCH;
                    condition_valid = 1'b1;
                    condition = instr_hw1[9:6];
                    if (instr_hw2[12] == 1'b0) begin
                        // Conditional B.W, encoding T3.
                        branch_kind = BR_CONDITIONAL;
                        imm32 = {{11{instr_hw1[10]}},
                                 instr_hw1[10],
                                 instr_hw2[11],
                                 instr_hw2[13],
                                 instr_hw1[5:0],
                                 instr_hw2[10:0],
                                 1'b0};
                        imm_valid = 1'b1;
                    end else begin
                        // Unconditional B.W, encoding T4.
                        branch_kind = BR_DIRECT;
                        imm32 = {{7{instr_hw1[10]}},
                                 instr_hw1[10],
                                 ~(instr_hw2[13] ^ instr_hw1[10]),
                                 ~(instr_hw2[11] ^ instr_hw1[10]),
                                 instr_hw1[9:0],
                                 instr_hw2[10:0],
                                 1'b0};
                        imm_valid = 1'b1;
                        condition_valid = 1'b0;
                    end
                end else if (instr_hw2[15:14] == 2'b11) begin
                    // BL or BLX immediate.
                    op_group = `M3_OP_BRANCH;
                    branch_kind = BR_DIRECT;
                    branch_link = 1'b1;
                    condition_valid = 1'b0;
                    imm32 = {{7{instr_hw1[10]}},
                             instr_hw1[10],
                             ~(instr_hw2[13] ^ instr_hw1[10]),
                             ~(instr_hw2[11] ^ instr_hw1[10]),
                             instr_hw1[9:0],
                             instr_hw2[10:0],
                             1'b0};
                    imm_valid = 1'b1;
                    if (instr_hw2[12] == 1'b0) begin
                        branch_exchange = 1'b1;
                    end
                end else begin
                    // UDF.W is intentionally reported as an undefined
                    // instruction, which raises UsageFault in the core.
                    illegal = 1'b1;
                end

            // -----------------------------------------------------------------
            // Data processing with shifted register.
            // -----------------------------------------------------------------
            end else if ((instr_hw1[15:11] == 5'b11101) &&
                         (instr_hw1[10:9] == 2'b01)) begin
                rn = instr_hw1[3:0];
                rd = instr_hw2[11:8];
                rm = instr_hw2[3:0];
                setflags = instr_hw1[4];
                shift_type = instr_hw2[5:4];
                shift_amount = {instr_hw2[14:12], instr_hw2[7:6]};

                // Normalize the encoded zero count, which otherwise means
                // different things for the four shift types.
                if ((shift_type == 2'd1) || (shift_type == 2'd2)) begin
                    if (shift_amount == 6'd0) begin
                        shift_amount = 6'd32;
                    end
                end

                case (instr_hw1[8:5])
                    4'h0: begin
                        if (rd == 4'hF) begin
                            op_group = `M3_OP_TST;
                            setflags = 1'b1;
                        end else begin
                            op_group = `M3_OP_AND;
                        end
                    end
                    4'h1: begin
                        op_group = `M3_OP_AND; // BIC.
                        invert_operand_b = 1'b1;
                    end
                    4'h2: begin
                        op_group = `M3_OP_ORR;
                        if (rn == 4'hF) begin
                            op_group = `M3_OP_MOV;
                            sub_op = SUB_MOV_SHIFT;
                            if ((shift_type == 2'd0) &&
                                (shift_amount == 6'd0)) begin
                                sub_op = SUB_MOV_REG;
                            end else if ((shift_type == 2'd3) &&
                                         (shift_amount == 6'd0)) begin
                                sub_op = SUB_RRX;
                            end
                        end
                    end
                    4'h3: begin
                        op_group = `M3_OP_ORR;
                        invert_operand_b = 1'b1;
                        if (rn == 4'hF) begin
                            op_group = `M3_OP_MOV;
                            sub_op = SUB_MVN;
                            invert_operand_b = 1'b0;
                            invert_operand_a = 1'b1;
                        end
                    end
                    4'h4: begin
                        if (rd == 4'hF) begin
                            op_group = `M3_OP_EOR; // TEQ.
                            setflags = 1'b1;
                            sub_op = SUB_TEQ;
                        end else begin
                            op_group = `M3_OP_EOR;
                        end
                    end
                    4'h6: begin
                        // PKHBT/PKHTB are part of the optional DSP extension.
                        unsupported = 1'b1;
                    end
                    4'h8: begin
                        if (rd == 4'hF) begin
                            op_group = `M3_OP_ADD; // CMN.
                            setflags = 1'b1;
                            sub_op = SUB_CMN;
                        end else begin
                            op_group = `M3_OP_ADD;
                        end
                    end
                    4'hA: op_group = `M3_OP_ADC;
                    4'hB: op_group = `M3_OP_SBC;
                    4'hD: begin
                        if (rd == 4'hF) begin
                            op_group = `M3_OP_CMP;
                            setflags = 1'b1;
                        end else begin
                            op_group = `M3_OP_SUB;
                        end
                    end
                    4'hE: op_group = `M3_OP_RSB;
                    default: illegal = 1'b1;
                endcase

            // -----------------------------------------------------------------
            // 32-bit load/store multiple and dual/exclusive/table branch.
            // The shared prefix is based on encoding T2 in A5.3.5/A5.3.6.
            // -----------------------------------------------------------------
            end else if (instr_hw1[15:9] == 7'b1110100) begin
                rn = instr_hw1[3:0];
                // TBB/TBH uses the fixed E8D prefix and a compact second
                // halfword with the index register in Rm.
                if (instr_hw1[15:4] == 12'hE8D) begin
                    op_group = `M3_OP_BRANCH;
                    branch_kind = BR_TABLE;
                    sub_op = SUB_TBB;
                    rm = instr_hw2[3:0];
                    branch_table_halfword = instr_hw2[4];
                    if (instr_hw2[4]) begin
                        sub_op = SUB_TBH;
                    end
                // STREX/LDREX word forms use E84x/E85x.
                end else if (instr_hw1[7:4] == 4'h4) begin
                    op_group = `M3_OP_STORE;
                    is_store = 1'b1;
                    is_exclusive = 1'b1;
                    rt2 = instr_hw2[15:12]; // Rt
                    rd = instr_hw2[11:8];   // status destination
                    imm32 = {24'b0, instr_hw2[7:0], 2'b00};
                    imm_valid = 1'b1;
                    rn = instr_hw1[3:0];
                end else if (instr_hw1[7:4] == 4'h5) begin
                    op_group = `M3_OP_LOAD;
                    is_load = 1'b1;
                    is_exclusive = 1'b1;
                    rd = instr_hw2[15:12]; // Rt
                    imm32 = {24'b0, instr_hw2[7:0], 2'b00};
                    imm_valid = 1'b1;
                    rn = instr_hw1[3:0];
                end else if ((instr_hw1[7:4] == 4'hC) ||
                             (instr_hw1[7:4] == 4'hD)) begin
                    // STRD/LDRD immediate forms.
                    pre_index = instr_hw1[8];
                    add_offset = instr_hw1[7];
                    writeback = instr_hw1[5];
                    post_index = ~pre_index && writeback;
                    is_store = ~instr_hw1[4];
                    is_load = instr_hw1[4];
                    is_dual = 1'b1;
                    op_group = is_load ? `M3_OP_LOAD : `M3_OP_STORE;
                    rd = instr_hw2[15:12];
                    rt2 = instr_hw2[11:8];
                    imm32 = add_offset ? {22'b0, instr_hw2[7:0], 2'b00}
                                      : -{22'b0, instr_hw2[7:0], 2'b00};
                    imm_valid = 1'b1;
                    sub_op = is_load ? SUB_LDRD : SUB_STRD;
                    if (!writeback && !pre_index) begin
                        illegal = 1'b1;
                    end
                // Remaining E8/E9 forms are ordinary LDM/STM. Keeping this
                // test after the fixed dual/exclusive prefixes avoids
                // misclassifying TBB and STREX, which share the broad family.
                end else begin
                    writeback = instr_hw1[5];
                    is_load = instr_hw1[4];
                    is_store = ~instr_hw1[4];
                    op_group = `M3_OP_MULTI;
                    is_multiple = 1'b1;
                    reglist = instr_hw2;
                    // E8: increment after, E9: decrement before.
                    if (instr_hw1[8] == 1'b1) begin
                        address_mode = ADDR_DECREMENT_BEFORE;
                        pre_index = 1'b1;
                    end else begin
                        address_mode = ADDR_INCREMENT_AFTER;
                        pre_index = 1'b0;
                    end
                    if (is_load) begin
                        sub_op = SUB_LDM;
                        if ((rn == 4'd13) && writeback) begin
                            sub_op = SUB_POP;
                        end
                    end else begin
                        sub_op = SUB_STM;
                        if ((rn == 4'd13) && writeback) begin
                            sub_op = SUB_PUSH;
                        end
                    end
                end

            // -----------------------------------------------------------------
            // 32-bit load/store single data item.
            // Positive immediate forms use F8/F9; the T4 indexed forms set
            // second-halfword bit 11 and carry P/U/W explicitly.
            // -----------------------------------------------------------------
            end else if ((instr_hw1[15:11] == 5'b11111) &&
                         (instr_hw1[10:8] == 3'b000)) begin
                op_group = `M3_OP_LOAD;
                is_load = 1'b1;
                rn = instr_hw1[3:0];
                literal_base = (rn == 4'hF);
                case (instr_hw1[7:4])
                    4'hD: begin
                        mem_size = `M3_SIZE_WORD;
                        rd = instr_hw2[15:12];
                        imm32 = {20'b0, instr_hw2[11:0]};
                        imm_valid = 1'b1;
                    end
                    4'hC: begin
                        op_group = `M3_OP_STORE;
                        is_load = 1'b0;
                        is_store = 1'b1;
                        mem_size = `M3_SIZE_WORD;
                        rd = instr_hw2[15:12];
                        imm32 = {20'b0, instr_hw2[11:0]};
                        imm_valid = 1'b1;
                    end
                    4'h9: begin
                        mem_size = `M3_SIZE_BYTE;
                        rd = instr_hw2[15:12];
                        imm32 = {20'b0, instr_hw2[11:0]};
                        imm_valid = 1'b1;
                    end
                    4'h8: begin
                        op_group = `M3_OP_STORE;
                        is_load = 1'b0;
                        is_store = 1'b1;
                        mem_size = `M3_SIZE_BYTE;
                        rd = instr_hw2[15:12];
                        imm32 = {20'b0, instr_hw2[11:0]};
                        imm_valid = 1'b1;
                    end
                    4'hB: begin
                        mem_size = `M3_SIZE_HALF;
                        rd = instr_hw2[15:12];
                        imm32 = {20'b0, instr_hw2[11:0]};
                        imm_valid = 1'b1;
                    end
                    4'hA: begin
                        op_group = `M3_OP_STORE;
                        is_load = 1'b0;
                        is_store = 1'b1;
                        mem_size = `M3_SIZE_HALF;
                        rd = instr_hw2[15:12];
                        imm32 = {20'b0, instr_hw2[11:0]};
                        imm_valid = 1'b1;
                    end
                    4'h5, 4'h4, 4'h3, 4'h2, 4'h1, 4'h0: begin
                        // Register-offset form for word, halfword, or byte.
                        offset_is_register = 1'b1;
                        rd = instr_hw2[15:12];
                        rm = instr_hw2[3:0];
                        shift_amount = {4'b0, instr_hw2[5:4]};
                        case (instr_hw1[7:4])
                            4'h5, 4'h4: mem_size = `M3_SIZE_WORD;
                            4'h3, 4'h2: mem_size = `M3_SIZE_HALF;
                            default:    mem_size = `M3_SIZE_BYTE;
                        endcase
                        if ((instr_hw1[7:4] == 4'h4) ||
                            (instr_hw1[7:4] == 4'h2) ||
                            (instr_hw1[7:4] == 4'h0)) begin
                            op_group = `M3_OP_STORE;
                            is_load = 1'b0;
                            is_store = 1'b1;
                        end
                    end
                    default: illegal = 1'b1;
                endcase
                if ((instr_hw1[7:4] <= 4'h7) && instr_hw2[11]) begin
                    // Indexed T4 form. Bit 11 is fixed one and separates this
                    // from an immediate/register displacement encoding.
                    offset_is_register = 1'b0;
                    pre_index = instr_hw2[10];
                    add_offset = instr_hw2[9];
                    writeback = instr_hw2[8];
                    post_index = ~pre_index && writeback;
                    imm32 = add_offset ? {24'b0, instr_hw2[7:0]}
                                      : -{24'b0, instr_hw2[7:0]};
                    imm_valid = 1'b1;
                    if (!pre_index && !writeback) begin
                        illegal = 1'b1;
                    end
                end

            // -----------------------------------------------------------------
            // 32-bit register data processing.
            // Primary family: FAxx with op1 in bits 7:4.
            // -----------------------------------------------------------------
            end else if ((instr_hw1[15:11] == 5'b11111) &&
                         (instr_hw1[10:8] == 3'b010)) begin
                rn = instr_hw1[3:0];
                rd = instr_hw2[11:8];
                rm = instr_hw2[3:0];
                case (instr_hw1[7:4])
                    4'h0: begin
                        op_group = `M3_OP_LSL;
                        shift_by_reg = 1'b1;
                        rs = instr_hw2[3:0];
                    end
                    4'h1: begin
                        op_group = `M3_OP_LSR;
                        shift_by_reg = 1'b1;
                        rs = instr_hw2[3:0];
                    end
                    4'h2: begin
                        op_group = `M3_OP_ASR;
                        shift_by_reg = 1'b1;
                        rs = instr_hw2[3:0];
                    end
                    4'h3: begin
                        op_group = `M3_OP_ROR;
                        shift_by_reg = 1'b1;
                        rs = instr_hw2[3:0];
                    end
                    4'h4: begin
                        op_group = `M3_OP_MOV;
                        sub_op = SUB_SXTB;
                    end
                    4'h5: begin
                        op_group = `M3_OP_MOV;
                        sub_op = SUB_UXTB;
                    end
                    4'h9: begin
                        op_group = `M3_OP_MOV;
                        case (instr_hw2[7:4])
                            4'h8: sub_op = SUB_REV;
                            4'h9: sub_op = SUB_REV16;
                            4'hB: sub_op = SUB_REVSH;
                            default: unsupported = 1'b1;
                        endcase
                    end
                    4'hB: begin
                        op_group = `M3_OP_MOV;
                        case (instr_hw2[7:4])
                            4'h8: sub_op = SUB_CLZ;
                            4'hA: sub_op = SUB_RBIT;
                            default: unsupported = 1'b1;
                        endcase
                    end
                    default: unsupported = 1'b1;
                endcase

            // -----------------------------------------------------------------
            // 32-bit multiply and divide.
            // -----------------------------------------------------------------
            end else if ((instr_hw1[15:11] == 5'b11111) &&
                         (instr_hw1[10:8] == 3'b011)) begin
                rn = instr_hw1[3:0];
                rm = instr_hw2[3:0];
                rd = instr_hw2[11:8];
                ra = instr_hw2[15:12];

                case (instr_hw1[7:4])
                    4'h0: begin
                        op_group = `M3_OP_MUL;
                        if (instr_hw2[15:12] == 4'hF) begin
                            sub_op = SUB_NONE; // MUL
                        end else begin
                            sub_op = SUB_MLA;
                            multiply_accumulate = 1'b1;
                        end
                    end
                    4'h8: begin
                        op_group = `M3_OP_MUL;
                        sub_op = SUB_SMULL;
                        multiply_signed = 1'b1;
                        result_is_64bit = 1'b1;
                        rd = instr_hw2[15:12]; // RdLo
                        rt2 = instr_hw2[11:8]; // RdHi
                    end
                    4'h9: begin
                        op_group = `M3_OP_DIV;
                        multiply_signed = 1'b1;
                        rd = instr_hw2[11:8];
                    end
                    4'hA: begin
                        op_group = `M3_OP_MUL;
                        sub_op = SUB_UMULL;
                        result_is_64bit = 1'b1;
                        rd = instr_hw2[15:12];
                        rt2 = instr_hw2[11:8];
                    end
                    4'hB: begin
                        op_group = `M3_OP_DIV;
                        rd = instr_hw2[11:8];
                    end
                    4'hC: begin
                        op_group = `M3_OP_MUL;
                        sub_op = SUB_SMLAL;
                        multiply_signed = 1'b1;
                        multiply_accumulate = 1'b1;
                        result_is_64bit = 1'b1;
                        rd = instr_hw2[15:12];
                        rt2 = instr_hw2[11:8];
                    end
                    4'hE: begin
                        op_group = `M3_OP_MUL;
                        sub_op = SUB_UMLAL;
                        multiply_accumulate = 1'b1;
                        result_is_64bit = 1'b1;
                        rd = instr_hw2[15:12];
                        rt2 = instr_hw2[11:8];
                    end
                    default: begin
                        // The remaining FBxx encodings are DSP-extended
                        // halfword, dual, or absolute-difference operations.
                        unsupported = 1'b1;
                    end
                endcase

            end else begin
                // Floating-point and coprocessor encodings are not executable
                // in M3E-1. They remain distinguishable from undefined space.
                unsupported = 1'b1;
            end
        end else begin
            // =================================================================
            // 16-bit Thumb encoding.
            // =================================================================

            // Shift by immediate.
            if ((instr_hw1[15:11] == 5'b00000) ||
                (instr_hw1[15:11] == 5'b00001) ||
                (instr_hw1[15:11] == 5'b00010)) begin
                rd = instr_hw1[2:0];
                rm = instr_hw1[5:3];
                setflags = 1'b1;
                case (instr_hw1[12:11])
                    2'b00: begin
                        op_group = `M3_OP_LSL;
                        shift_type = 2'd0;
                        shift_amount = {1'b0, instr_hw1[10:6]};
                        if (instr_hw1[10:6] == 5'd0) begin
                            // LSL #0 is the architectural MOV (register)
                            // encoding. The shift datapath still computes it
                            // as a zero-count LSL.
                            op_group = `M3_OP_MOV;
                            sub_op = SUB_MOV_REG;
                        end
                    end
                    2'b01: begin
                        op_group = `M3_OP_LSR;
                        shift_type = 2'd1;
                        if (instr_hw1[10:6] == 5'd0) begin
                            shift_amount = 6'd32;
                        end else begin
                            shift_amount = {1'b0, instr_hw1[10:6]};
                        end
                    end
                    default: begin
                        op_group = `M3_OP_ASR;
                        shift_type = 2'd2;
                        if (instr_hw1[10:6] == 5'd0) begin
                            shift_amount = 6'd32;
                        end else begin
                            shift_amount = {1'b0, instr_hw1[10:6]};
                        end
                    end
                endcase

            // ADD/SUB register or 3-bit immediate.
            end else if (instr_hw1[15:11] == 5'b00011) begin
                rd = instr_hw1[2:0];
                rn = instr_hw1[5:3];
                if (instr_hw1[10:9] == 2'b00) begin
                    op_group = `M3_OP_ADD;
                    rm = instr_hw1[8:6];
                    setflags = 1'b1;
                end else if (instr_hw1[10:9] == 2'b01) begin
                    op_group = `M3_OP_SUB;
                    rm = instr_hw1[8:6];
                    setflags = 1'b1;
                end else begin
                    if (instr_hw1[10:9] == 2'b10) begin
                        op_group = `M3_OP_ADD;
                    end else begin
                        op_group = `M3_OP_SUB;
                    end
                    imm32 = {29'b0, instr_hw1[8:6]};
                    imm_valid = 1'b1;
                    setflags = 1'b1;
                    rm = 4'd0;
                end

            // MOV/CMP/ADD/SUB with an 8-bit immediate.
            end else if (instr_hw1[15:11] >= 5'b00100 &&
                         instr_hw1[15:11] <= 5'b00111) begin
                rd = instr_hw1[10:8];
                // ADD/SUB/CMP immediate use Rd as their first source.
                rn = instr_hw1[10:8];
                imm32 = {24'b0, instr_hw1[7:0]};
                imm_valid = 1'b1;
                setflags = 1'b1;
                case (instr_hw1[15:11])
                    5'b00100: begin
                        op_group = `M3_OP_MOV;
                        sub_op = SUB_MOV_IMM;
                    end
                    5'b00101: begin
                        op_group = `M3_OP_CMP;
                    end
                    5'b00110: op_group = `M3_OP_ADD;
                    default: op_group = `M3_OP_SUB;
                endcase

            // Data processing, register operand.
            end else if (instr_hw1[15:10] == 6'b010000) begin
                rd = instr_hw1[2:0];
                rn = instr_hw1[2:0];
                rm = instr_hw1[5:3];
                rs = instr_hw1[5:3];
                case (instr_hw1[9:6])
                    4'h0: begin op_group = `M3_OP_AND; setflags = 1'b1; end
                    4'h1: begin op_group = `M3_OP_EOR; setflags = 1'b1; end
                    4'h2: begin
                        op_group = `M3_OP_LSL;
                        shift_by_reg = 1'b1;
                        setflags = 1'b1;
                    end
                    4'h3: begin
                        op_group = `M3_OP_LSR;
                        shift_by_reg = 1'b1;
                        setflags = 1'b1;
                    end
                    4'h4: begin
                        op_group = `M3_OP_ASR;
                        shift_by_reg = 1'b1;
                        setflags = 1'b1;
                    end
                    4'h5: begin op_group = `M3_OP_ADC; setflags = 1'b1; end
                    4'h6: begin op_group = `M3_OP_SBC; setflags = 1'b1; end
                    4'h7: begin
                        op_group = `M3_OP_ROR;
                        shift_by_reg = 1'b1;
                        setflags = 1'b1;
                    end
                    4'h8: begin op_group = `M3_OP_TST; setflags = 1'b1; end
                    4'h9: begin
                        op_group = `M3_OP_RSB;
                        setflags = 1'b1;
                        rn = 4'd0;
                    end
                    4'hA: begin op_group = `M3_OP_CMP; setflags = 1'b1; end
                    4'hB: begin
                        op_group = `M3_OP_ADD;
                        sub_op = SUB_CMN;
                        setflags = 1'b1;
                    end
                    4'hC: begin op_group = `M3_OP_ORR; setflags = 1'b1; end
                    4'hD: begin op_group = `M3_OP_MUL; setflags = 1'b0; end
                    4'hE: begin
                        op_group = `M3_OP_AND;
                        setflags = 1'b1;
                        invert_operand_b = 1'b1;
                    end
                    default: begin
                        op_group = `M3_OP_MOV;
                        sub_op = SUB_MVN;
                        setflags = 1'b1;
                        invert_operand_a = 1'b1;
                    end
                endcase

            // High-register operations and branch/exchange.
            end else if (instr_hw1[15:10] == 6'b010001) begin
                rd = {instr_hw1[7], instr_hw1[2:0]};
                rm = instr_hw1[6:3];
                if ((instr_hw1[9:8] == 2'b00) ||
                    (instr_hw1[9:8] == 2'b10)) begin
                    op_group = `M3_OP_ADD; // ADD and MOV both use this path;
                    sub_op = (instr_hw1[9:8] == 2'b10) ? SUB_MOV_REG : SUB_NONE;
                    if (instr_hw1[9:8] == 2'b10) begin
                        op_group = `M3_OP_MOV;
                        rn = 4'd0;
                    end else begin
                        rn = rd;
                    end
                end else if (instr_hw1[9:8] == 2'b01) begin
                    op_group = `M3_OP_CMP;
                    rn = rd;
                end else if (instr_hw1[7] == 1'b0) begin
                    op_group = `M3_OP_BRANCH;
                    branch_kind = BR_REGISTER;
                    branch_exchange = 1'b1;
                end else begin
                    op_group = `M3_OP_BRANCH;
                    branch_kind = BR_REGISTER;
                    branch_exchange = 1'b1;
                    branch_link = 1'b1;
                end

            // Load/store register offset.
            end else if (instr_hw1[15:12] == 4'b0101) begin
                offset_is_register = 1'b1;
                rd = instr_hw1[2:0];
                rn = instr_hw1[5:3];
                rm = instr_hw1[8:6];
                imm32 = {29'b0, instr_hw1[8:6]};
                imm_valid = 1'b1; // Kept for trace/debug; execution uses Rm.
                case (instr_hw1[11:9])
                    3'b000: begin op_group = `M3_OP_STORE; is_store = 1'b1; mem_size = `M3_SIZE_WORD; end
                    3'b001: begin op_group = `M3_OP_STORE; is_store = 1'b1; mem_size = `M3_SIZE_HALF; end
                    3'b010: begin op_group = `M3_OP_STORE; is_store = 1'b1; mem_size = `M3_SIZE_BYTE; end
                    3'b011: begin op_group = `M3_OP_LOAD; is_load = 1'b1; mem_size = `M3_SIZE_BYTE; mem_signed = 1'b1; end
                    3'b100: begin op_group = `M3_OP_LOAD; is_load = 1'b1; mem_size = `M3_SIZE_WORD; end
                    3'b101: begin op_group = `M3_OP_LOAD; is_load = 1'b1; mem_size = `M3_SIZE_HALF; end
                    3'b110: begin op_group = `M3_OP_LOAD; is_load = 1'b1; mem_size = `M3_SIZE_BYTE; end
                    default: begin op_group = `M3_OP_LOAD; is_load = 1'b1; mem_size = `M3_SIZE_HALF; mem_signed = 1'b1; end
                endcase

            // Load/store word/byte/halfword immediate.
            end else if ((instr_hw1[15:12] == 4'b0110) ||
                         (instr_hw1[15:12] == 4'b0111) ||
                         (instr_hw1[15:12] == 4'b1000)) begin
                rn = instr_hw1[5:3];
                rd = instr_hw1[2:0];
                is_load = instr_hw1[11];
                is_store = ~instr_hw1[11];
                op_group = is_load ? `M3_OP_LOAD : `M3_OP_STORE;
                imm_valid = 1'b1;
                case (instr_hw1[15:12])
                    4'b0110: begin
                        mem_size = `M3_SIZE_WORD;
                        imm32 = {22'b0, instr_hw1[10:6], 2'b00};
                    end
                    4'b0111: begin
                        mem_size = `M3_SIZE_BYTE;
                        imm32 = {27'b0, instr_hw1[10:6]};
                    end
                    default: begin
                        mem_size = `M3_SIZE_HALF;
                        imm32 = {23'b0, instr_hw1[10:6], 1'b0};
                    end
                endcase

            // Load word from a PC-relative literal pool. PC is aligned to a
            // word boundary and the eight-bit offset is scaled by four.
            end else if (instr_hw1[15:11] == 5'b01001) begin
                rd = instr_hw1[10:8];
                rn = 4'd15;
                op_group = `M3_OP_LOAD;
                is_load = 1'b1;
                is_store = 1'b0;
                literal_base = 1'b1;
                mem_size = `M3_SIZE_WORD;
                imm32 = {22'b0, instr_hw1[7:0], 2'b00};
                imm_valid = 1'b1;

            // SP-relative load/store.
            end else if (instr_hw1[15:12] == 4'b1001) begin
                rn = 4'd13;
                rd = instr_hw1[10:8];
                is_load = instr_hw1[11];
                is_store = ~instr_hw1[11];
                op_group = is_load ? `M3_OP_LOAD : `M3_OP_STORE;
                mem_size = `M3_SIZE_WORD;
                imm32 = {22'b0, instr_hw1[7:0], 2'b00};
                imm_valid = 1'b1;

            // ADD PC/SP and immediate, or form a PC-relative address.
            end else if (instr_hw1[15:12] == 4'b1010) begin
                rd = instr_hw1[10:8];
                rn = instr_hw1[11] ? 4'd13 : 4'd15;
                op_group = `M3_OP_ADD;
                imm32 = {22'b0, instr_hw1[7:0], 2'b00};
                imm_valid = 1'b1;
                if (rn == 4'd15) begin
                    sub_op = SUB_ADR;
                end

            // Miscellaneous 16-bit instructions.
            end else if (instr_hw1[15:12] == 4'b1011) begin
                // CBZ/CBNZ: 1011 op 0 i 1 imm5 Rn.
                if ((instr_hw1[11:8] == 4'b0001) ||
                    (instr_hw1[11:8] == 4'b1001)) begin
                    op_group = `M3_OP_BRANCH;
                    branch_kind = instr_hw1[11] ? BR_CBNZ : BR_CBZ;
                    imm32 = {25'b0, instr_hw1[9], instr_hw1[7:3], 1'b0};
                    imm_valid = 1'b1;
                    rn = instr_hw1[2:0];

                // ADD/SUB SP immediate.
                end else if (instr_hw1[11:8] == 4'b0000) begin
                    rn = 4'd13;
                    rd = 4'd13;
                    op_group = instr_hw1[7] ? `M3_OP_ADD : `M3_OP_SUB;
                    add_offset = instr_hw1[7];
                    imm32 = {24'b0, instr_hw1[6:0], 2'b00};
                    imm_valid = 1'b1;

                // Sign/zero extension of a low register.
                end else if (instr_hw1[11:9] == 3'b001) begin
                    op_group = `M3_OP_MOV;
                    rd = instr_hw1[2:0];
                    rm = instr_hw1[5:3];
                    case (instr_hw1[7:6])
                        2'b00: sub_op = SUB_SXTH;
                        2'b01: sub_op = SUB_SXTB;
                        2'b10: sub_op = SUB_UXTH;
                        2'b11: sub_op = SUB_UXTB;
                    endcase

                // PUSH/POP with optional LR/PC.
                end else if (instr_hw1[11:9] == 3'b010) begin
                    op_group = `M3_OP_MULTI;
                    is_store = 1'b1;
                    is_multiple = 1'b1;
                    rn = 4'd13;
                    writeback = 1'b1;
                    address_mode = ADDR_DECREMENT_BEFORE;
                    reglist = {1'b0, instr_hw1[8], 6'b0, instr_hw1[7:0]};
                    sub_op = SUB_PUSH;
                end else if (instr_hw1[11:9] == 3'b110) begin
                    op_group = `M3_OP_MULTI;
                    is_load = 1'b1;
                    is_multiple = 1'b1;
                    rn = 4'd13;
                    writeback = 1'b1;
                    address_mode = ADDR_INCREMENT_AFTER;
                    reglist = {instr_hw1[8], 7'b0, instr_hw1[7:0]};
                    sub_op = SUB_POP;

                // CPS uses B66x. Only the I and F mask effects are relevant.
                end else if (instr_hw1[11:5] == 7'b0110011) begin
                    op_group = `M3_OP_SYSTEM;
                    system_operation = SYS_CPS;
                    imm32 = {24'b0, instr_hw1[4:0]};
                    imm_valid = 1'b1;

                // REV, REV16, REVSH.
                end else if (instr_hw1[11:6] == 6'b101000) begin
                    op_group = `M3_OP_MOV;
                    rd = instr_hw1[2:0];
                    rm = instr_hw1[5:3];
                    sub_op = SUB_REV;
                end else if (instr_hw1[11:6] == 6'b101001) begin
                    op_group = `M3_OP_MOV;
                    rd = instr_hw1[2:0];
                    rm = instr_hw1[5:3];
                    sub_op = SUB_REV16;
                end else if (instr_hw1[11:6] == 6'b101011) begin
                    op_group = `M3_OP_MOV;
                    rd = instr_hw1[2:0];
                    rm = instr_hw1[5:3];
                    sub_op = SUB_REVSH;

                // BKPT.
                end else if (instr_hw1[11:8] == 4'b1110) begin
                    op_group = `M3_OP_EXCEPTION;
                    system_operation = SYS_BKPT;
                    imm32 = {24'b0, instr_hw1[7:0]};
                    imm_valid = 1'b1;

                // IT and hint encodings.
                end else if (instr_hw1[11:8] == 4'b1111) begin
                    if (instr_hw1[3:0] != 4'b0000) begin
                        op_group = `M3_OP_SYSTEM;
                        system_operation = SYS_NOP;
                        it_first_condition = instr_hw1[7:4];
                        it_mask = instr_hw1[3:0];
                        condition = instr_hw1[7:4];
                        condition_valid = 1'b1;
                        if ((instr_hw1[7:4] == 4'hF) ||
                            ((instr_hw1[7:4] == 4'hE) &&
                             (instr_hw1[3:0] != 4'b1000))) begin
                            unpredictable = 1'b1;
                        end
                    end else begin
                        op_group = `M3_OP_NOP;
                        system_operation = SYS_NOP;
                        case (instr_hw1[7:4])
                            4'h0: system_operation = SYS_NOP;
                            4'h1: system_operation = SYS_YIELD;
                            4'h2: system_operation = SYS_WFE;
                            4'h3: system_operation = SYS_WFI;
                            4'h4: system_operation = SYS_SEV;
                            default: unpredictable = 1'b1;
                        endcase
                    end
                end else begin
                    illegal = 1'b1;
                end

            // LDMIA.
            end else if (instr_hw1[15:12] == 4'b1100) begin
                op_group = `M3_OP_MULTI;
                is_load = 1'b1;
                is_multiple = 1'b1;
                rn = instr_hw1[10:8];
                reglist = {8'b0, instr_hw1[7:0]};
                writeback = 1'b1;
                address_mode = ADDR_INCREMENT_AFTER;
                sub_op = SUB_LDM;

            // Conditional branch, UDF16, and SVC.
            end else if (instr_hw1[15:12] == 4'b1101) begin
                if (instr_hw1[11:8] == 4'b1111) begin
                    op_group = `M3_OP_EXCEPTION;
                    system_operation = SYS_SVC;
                    imm32 = {24'b0, instr_hw1[7:0]};
                    imm_valid = 1'b1;
                end else if (instr_hw1[11:8] == 4'b1110) begin
                    op_group = `M3_OP_UNDEFINED;
                    system_operation = SYS_UDF;
                    illegal = 1'b1;
                end else begin
                    op_group = `M3_OP_BRANCH;
                    branch_kind = BR_CONDITIONAL;
                    condition = instr_hw1[11:8];
                    condition_valid = 1'b1;
                    imm32 = {{23{instr_hw1[7]}},
                             instr_hw1[7:0], 1'b0};
                    imm_valid = 1'b1;
                end

            // Unconditional branch.
            end else if (instr_hw1[15:11] == 5'b11100) begin
                op_group = `M3_OP_BRANCH;
                branch_kind = BR_DIRECT;
                imm32 = {{20{instr_hw1[10]}},
                         instr_hw1[10:0], 1'b0};
                imm_valid = 1'b1;

            end else begin
                illegal = 1'b1;
            end
        end

        // Most data-processing and load instructions produce a register
        // result. Branches, stores, compares, tests, barriers, and
        // multi-register transfers are handled by dedicated state updates.
        if ((op_group == `M3_OP_MOV) ||
            (op_group == `M3_OP_ADD) ||
            (op_group == `M3_OP_SUB) ||
            (op_group == `M3_OP_AND) ||
            (op_group == `M3_OP_ORR) ||
            (op_group == `M3_OP_EOR) ||
            (op_group == `M3_OP_ADC) ||
            (op_group == `M3_OP_SBC) ||
            (op_group == `M3_OP_RSB) ||
            (op_group == `M3_OP_MUL) ||
            (op_group == `M3_OP_DIV) ||
            (op_group == `M3_OP_LSL) ||
            (op_group == `M3_OP_LSR) ||
            (op_group == `M3_OP_ASR) ||
            (op_group == `M3_OP_ROR) ||
            (op_group == `M3_OP_LOAD)) begin
            reg_write = 1'b1;
        end
        if ((op_group == `M3_OP_CMP) ||
            (op_group == `M3_OP_TST) ||
            (sub_op == SUB_CMN) ||
            (sub_op == SUB_TEQ) ||
            is_store ||
            (op_group == `M3_OP_MULTI)) begin
            reg_write = 1'b0;
        end
        // STREX is a store architecturally, but it also writes a success
        // status value to Rd.
        if (is_exclusive && is_store) begin
            reg_write = 1'b1;
        end
    end

endmodule
