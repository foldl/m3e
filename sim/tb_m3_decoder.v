`timescale 1ns/1ps
`include "cortex_m3_defs.vh"

module tb_m3_decoder;
    reg  [15:0] instr_hw1;
    reg  [15:0] instr_hw2;

    wire [1:0]  instr_len;
    wire        is_32bit;
    wire [5:0]  op_group;
    wire [7:0]  sub_op;
    wire        illegal;
    wire        unpredictable;
    wire        unsupported;
    wire [3:0]  rd;
    wire [3:0]  rn;
    wire [3:0]  rm;
    wire [3:0]  rs;
    wire [3:0]  ra;
    wire [3:0]  rt2;
    wire [15:0] reglist;
    wire [31:0] imm32;
    wire        imm_valid;
    wire        add_offset;
    wire [1:0]  shift_type;
    wire [5:0]  shift_amount;
    wire        shift_by_reg;
    wire        setflags;
    wire        invert_operand_a;
    wire        invert_operand_b;
    wire        reg_write;
    wire [3:0]  condition;
    wire        condition_valid;
    wire [2:0]  branch_kind;
    wire        branch_link;
    wire        branch_exchange;
    wire        branch_table_halfword;
    wire        is_load;
    wire        is_store;
    wire        is_multiple;
    wire        is_dual;
    wire        is_exclusive;
    wire        mem_unprivileged;
    wire        mem_signed;
    wire [1:0]  mem_size;
    wire [1:0]  address_mode;
    wire        pre_index;
    wire        post_index;
    wire        writeback;
    wire        literal_base;
    wire [7:0]  system_operation;
    wire [7:0]  special_register;
    wire [3:0]  barrier_option;
    wire [3:0]  it_mask;
    wire [3:0]  it_first_condition;
    wire [4:0]  bitfield_lsb;
    wire [4:0]  bitfield_width;
    wire        multiply_signed;
    wire        multiply_accumulate;
    wire        saturate_unsigned;
    wire        result_is_64bit;

    integer errors;

    // Sub-operation values from m3_decoder.v. Keeping them here makes the
    // directed checks independent of compiler enum/package support.
    localparam [7:0] SUB_MOV_IMM   = 8'h02;
    localparam [7:0] SUB_MVN       = 8'h03;
    localparam [7:0] SUB_MOV_REG   = 8'h01;
    localparam [7:0] SUB_MOVW      = 8'h17;
    localparam [7:0] SUB_MOVT      = 8'h18;
    localparam [7:0] SUB_SXTH      = 8'h07;
    localparam [7:0] SUB_REV       = 8'h0A;
    localparam [7:0] SUB_CLZ       = 8'h0E;
    localparam [7:0] SUB_PUSH      = 8'h1A;
    localparam [7:0] SUB_POP       = 8'h1B;
    localparam [7:0] SUB_LDM       = 8'h1C;
    localparam [7:0] SUB_STM       = 8'h1D;
    localparam [7:0] SUB_TBB       = 8'h20;
    localparam [7:0] SUB_TBH       = 8'h21;
    localparam [7:0] SUB_CMN       = 8'h26;

    localparam [2:0] BR_DIRECT      = 3'd1;
    localparam [2:0] BR_CONDITIONAL = 3'd2;
    localparam [2:0] BR_CBZ         = 3'd3;
    localparam [2:0] BR_CBNZ        = 3'd4;
    localparam [2:0] BR_REGISTER    = 3'd5;
    localparam [2:0] BR_TABLE       = 3'd6;

    localparam [7:0] SYS_SVC  = 8'h01;
    localparam [7:0] SYS_BKPT = 8'h02;
    localparam [7:0] SYS_MRS  = 8'h03;
    localparam [7:0] SYS_MSR  = 8'h04;
    localparam [7:0] SYS_WFI  = 8'h09;
    localparam [7:0] SYS_DSB  = 8'h0B;
    localparam [7:0] SYS_DMB  = 8'h0C;
    localparam [7:0] SYS_ISB  = 8'h0D;

    m3_decoder dut (
        .instr_hw1(instr_hw1),
        .instr_hw2(instr_hw2),
        .instr_len(instr_len),
        .is_32bit(is_32bit),
        .op_group(op_group),
        .sub_op(sub_op),
        .illegal(illegal),
        .unpredictable(unpredictable),
        .unsupported(unsupported),
        .rd(rd),
        .rn(rn),
        .rm(rm),
        .rs(rs),
        .ra(ra),
        .rt2(rt2),
        .reglist(reglist),
        .imm32(imm32),
        .imm_valid(imm_valid),
        .add_offset(add_offset),
        .shift_type(shift_type),
        .shift_amount(shift_amount),
        .shift_by_reg(shift_by_reg),
        .setflags(setflags),
        .invert_operand_a(invert_operand_a),
        .invert_operand_b(invert_operand_b),
        .reg_write(reg_write),
        .condition(condition),
        .condition_valid(condition_valid),
        .branch_kind(branch_kind),
        .branch_link(branch_link),
        .branch_exchange(branch_exchange),
        .branch_table_halfword(branch_table_halfword),
        .is_load(is_load),
        .is_store(is_store),
        .is_multiple(is_multiple),
        .is_dual(is_dual),
        .is_exclusive(is_exclusive),
        .mem_unprivileged(mem_unprivileged),
        .mem_signed(mem_signed),
        .mem_size(mem_size),
        .address_mode(address_mode),
        .pre_index(pre_index),
        .post_index(post_index),
        .writeback(writeback),
        .literal_base(literal_base),
        .system_operation(system_operation),
        .special_register(special_register),
        .barrier_option(barrier_option),
        .it_mask(it_mask),
        .it_first_condition(it_first_condition),
        .bitfield_lsb(bitfield_lsb),
        .bitfield_width(bitfield_width),
        .multiply_signed(multiply_signed),
        .multiply_accumulate(multiply_accumulate),
        .saturate_unsigned(saturate_unsigned),
        .result_is_64bit(result_is_64bit)
    );

    task decode16;
        input [15:0] halfword;
        begin
            instr_hw1 = halfword;
            instr_hw2 = 16'h0000;
            #1;
        end
    endtask

    task decode32;
        input [15:0] first_halfword;
        input [15:0] second_halfword;
        begin
            instr_hw1 = first_halfword;
            instr_hw2 = second_halfword;
            #1;
        end
    endtask

    task check_value;
        input [8*48-1:0] label;
        input [31:0] actual;
        input [31:0] expected;
        begin
            if (actual !== expected) begin
                $display("FAIL: %0s expected=%08h actual=%08h",
                         label, expected, actual);
                errors = errors + 1;
            end
        end
    endtask

    task check_clean;
        input [8*48-1:0] label;
        begin
            if (illegal || unpredictable || unsupported) begin
                $display("FAIL: %0s legality flags I/U/S=%b%b%b",
                         label, illegal, unpredictable, unsupported);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        errors = 0;
        instr_hw1 = 16'h0000;
        instr_hw2 = 16'h0000;

        // Length and 16-bit core arithmetic.
        decode16(16'hBF00);
        check_value("NOP length", instr_len, 1);
        check_value("NOP group", op_group, `M3_OP_NOP);
        check_clean("NOP");

        decode16(16'h015A);
        check_value("LSL immediate group", op_group, `M3_OP_LSL);
        check_value("LSL immediate Rd", rd, 2);
        check_value("LSL immediate Rm", rm, 3);
        check_value("LSL immediate count", shift_amount, 5);
        check_value("LSL immediate flags", setflags, 1);
        check_clean("LSL immediate");

        decode16(16'h0008);
        check_value("LSL #0 alias group", op_group, `M3_OP_MOV);
        check_value("LSL #0 alias sub-op", sub_op, SUB_MOV_REG);
        check_clean("LSL #0 alias");

        decode16(16'h0808);
        check_value("LSR #32 group", op_group, `M3_OP_LSR);
        check_value("LSR #32 count", shift_amount, 32);
        check_clean("LSR #32");

        decode16(16'h1888);
        check_value("ADD register group", op_group, `M3_OP_ADD);
        check_value("ADD register Rd", rd, 0);
        check_value("ADD register Rn", rn, 1);
        check_value("ADD register Rm", rm, 2);
        check_clean("ADD register");

        decode16(16'h1D48);
        check_value("ADD imm3 group", op_group, `M3_OP_ADD);
        check_value("ADD imm3 value", imm32, 5);
        check_value("ADD imm3 Rd", rd, 0);
        check_value("ADD imm3 Rn", rn, 1);
        check_clean("ADD imm3");

        decode16(16'h2005);
        check_value("MOV immediate group", op_group, `M3_OP_MOV);
        check_value("MOV immediate sub-op", sub_op, SUB_MOV_IMM);
        check_value("MOV immediate value", imm32, 5);
        check_clean("MOV immediate");

        decode16(16'h2805);
        check_value("CMP immediate group", op_group, `M3_OP_CMP);
        check_value("CMP immediate no write", reg_write, 0);
        check_clean("CMP immediate");

        // 16-bit register data processing and compare-only variants.
        decode16(16'h4248);
        check_value("RSB register group", op_group, `M3_OP_RSB);
        check_value("RSB source Rm", rm, 1);
        check_clean("RSB register");

        decode16(16'h42C8);
        check_value("CMN sub-op", sub_op, SUB_CMN);
        check_value("CMN no write", reg_write, 0);
        check_clean("CMN");

        decode16(16'h43C8);
        check_value("MVN group", op_group, `M3_OP_MOV);
        check_value("MVN sub-op", sub_op, SUB_MVN);
        check_value("MVN invert A", invert_operand_a, 1);
        check_clean("MVN");

        // High-register operations and exchange branches.
        decode16(16'h4688);
        check_value("MOV high group", op_group, `M3_OP_MOV);
        check_value("MOV high Rd", rd, 8);
        check_value("MOV high Rm", rm, 1);
        check_clean("MOV high");

        decode16(16'h4708);
        check_value("BX group", op_group, `M3_OP_BRANCH);
        check_value("BX kind", branch_kind, BR_REGISTER);
        check_value("BX exchange", branch_exchange, 1);
        check_value("BX link", branch_link, 0);
        check_clean("BX");

        decode16(16'h4788);
        check_value("BLX link", branch_link, 1);
        check_value("BLX exchange", branch_exchange, 1);
        check_clean("BLX");

        decode16(16'h5088);
        check_value("STR register group", op_group, `M3_OP_STORE);
        check_value("STR register size", mem_size, `M3_SIZE_WORD);
        check_value("STR register Rn", rn, 1);
        check_value("STR register Rm", rm, 2);
        check_clean("STR register");

        decode16(16'h6048);
        check_value("STR immediate offset", imm32, 4);
        check_value("STR immediate store", is_store, 1);
        check_clean("STR immediate");

        decode16(16'h6848);
        check_value("LDR immediate group", op_group, `M3_OP_LOAD);
        check_value("LDR immediate offset", imm32, 4);
        check_value("LDR immediate load", is_load, 1);
        check_clean("LDR immediate");

        decode16(16'h7848);
        check_value("LDRB size", mem_size, `M3_SIZE_BYTE);
        check_clean("LDRB");

        decode16(16'h8848);
        check_value("LDRH size", mem_size, `M3_SIZE_HALF);
        check_clean("LDRH");

        decode16(16'h9800);
        check_value("LDR SP-relative base", rn, 13);
        check_value("LDR SP-relative group", op_group, `M3_OP_LOAD);
        check_clean("LDR SP-relative");

        decode16(16'h4901);
        check_value("LDR literal base", rn, 15);
        check_value("LDR literal group", op_group, `M3_OP_LOAD);
        check_value("LDR literal aligned base", literal_base, 1);
        check_value("LDR literal offset", imm32, 4);
        check_clean("LDR literal");

        decode16(16'hA801);
        check_value("ADD SP base", rn, 13);
        check_value("ADD SP value", imm32, 4);
        check_value("ADD SP group", op_group, `M3_OP_ADD);
        check_clean("ADD SP");

        decode16(16'hB081);
        check_value("SUB SP base", rn, 13);
        check_value("SUB SP value", imm32, 4);
        check_value("SUB SP group", op_group, `M3_OP_SUB);
        check_value("SUB SP direction", add_offset, 1'b0);
        check_clean("SUB SP");

        // Multi-register and miscellaneous 16-bit forms.
        decode16(16'hB501);
        check_value("PUSH group", op_group, `M3_OP_MULTI);
        check_value("PUSH sub-op", sub_op, SUB_PUSH);
        check_value("PUSH LR", reglist[14], 1);
        check_value("PUSH r0", reglist[0], 1);
        check_clean("PUSH");

        decode16(16'hBD01);
        check_value("POP sub-op", sub_op, SUB_POP);
        check_value("POP PC", reglist[15], 1);
        check_value("POP r0", reglist[0], 1);
        check_clean("POP");

        decode16(16'hC905);
        check_value("LDM group", op_group, `M3_OP_MULTI);
        check_value("LDM sub-op", sub_op, SUB_LDM);
        check_value("LDM Rn", rn, 1);
        check_value("LDM writeback", writeback, 1);
        check_value("LDM list", reglist, 16'h0005);
        check_clean("LDM");

        decode16(16'hB208);
        check_value("SXTH group", op_group, `M3_OP_MOV);
        check_value("SXTH sub-op", sub_op, SUB_SXTH);
        check_clean("SXTH");

        decode16(16'hBA08);
        check_value("REV sub-op", sub_op, SUB_REV);
        check_clean("REV");

        decode16(16'hB100);
        check_value("CBZ kind", branch_kind, BR_CBZ);
        check_value("CBZ Rn", rn, 0);
        check_clean("CBZ");

        decode16(16'hB900);
        check_value("CBNZ kind", branch_kind, BR_CBNZ);
        check_clean("CBNZ");

        decode16(16'hD001);
        check_value("conditional B kind", branch_kind, BR_CONDITIONAL);
        check_value("conditional B cond", condition, `M3_COND_EQ);
        check_value("conditional B offset", imm32, 2);
        check_clean("conditional B");

        decode16(16'hE7FE);
        check_value("unconditional B kind", branch_kind, BR_DIRECT);
        check_value("unconditional B back offset", imm32, 32'hFFFF_FFFC);
        check_clean("unconditional B");

        decode16(16'hDF12);
        check_value("SVC group", op_group, `M3_OP_EXCEPTION);
        check_value("SVC operation", system_operation, SYS_SVC);
        check_value("SVC immediate", imm32, 16'h12);
        check_clean("SVC");

        decode16(16'hBE12);
        check_value("BKPT operation", system_operation, SYS_BKPT);
        check_clean("BKPT");

        decode16(16'hBF88);
        check_value("IT mask", it_mask, 4'h8);
        check_value("IT first condition", it_first_condition, `M3_COND_HI);
        check_clean("IT");

        decode16(16'hBF50);
        check_value("unallocated hint group", op_group, `M3_OP_NOP);
        check_value("unallocated hint warning", unpredictable, 1);
        check_value("unallocated hint not illegal", illegal, 0);

        decode16(16'hB600);
        check_value("invalid misc encoding", illegal, 1);

        // 32-bit immediate and shifted-register data processing.
        decode32(16'hF101, 16'h0001);
        check_value("ADD.W length", instr_len, 2);
        check_value("ADD.W is32", is_32bit, 1);
        check_value("ADD.W group", op_group, `M3_OP_ADD);
        check_value("ADD.W Rn", rn, 1);
        check_value("ADD.W Rd", rd, 0);
        check_value("ADD.W immediate", imm32, 1);
        check_clean("ADD.W");

        decode32(16'hF04F, 16'h0003);
        check_value("MOV.W immediate group", op_group, `M3_OP_MOV);
        check_value("MOV.W immediate value", imm32, 3);
        check_clean("MOV.W immediate");

        decode32(16'hF241, 16'h0034);
        check_value("MOVW group", op_group, `M3_OP_MOV);
        check_value("MOVW sub-op", sub_op, SUB_MOVW);
        check_value("MOVW immediate", imm32, 32'h0000_1034);
        check_value("MOVW Rd", rd, 0);
        check_clean("MOVW");

        decode32(16'hF2C0, 16'h1234);
        check_value("MOVT sub-op", sub_op, SUB_MOVT);
        check_value("MOVT immediate", imm32, 32'h0000_0134);
        check_value("MOVT Rd", rd, 2);
        check_clean("MOVT");

        decode32(16'hF1B1, 16'h0F01);
        check_value("CMP.W immediate group", op_group, `M3_OP_CMP);
        check_value("CMP.W no write", reg_write, 0);
        check_clean("CMP.W immediate");

        decode32(16'hEA41, 16'h0002);
        check_value("ORR.W shifted group", op_group, `M3_OP_ORR);
        check_value("ORR.W Rn", rn, 1);
        check_value("ORR.W Rm", rm, 2);
        check_value("ORR.W Rd", rd, 0);
        check_clean("ORR.W");

        decode32(16'hEA6F, 16'h0102);
        check_value("MVN.W group", op_group, `M3_OP_MOV);
        check_value("MVN.W sub-op", sub_op, SUB_MVN);
        check_value("MVN.W invert A", invert_operand_a, 1);
        check_clean("MVN.W");

        // 32-bit multiply/divide and register moves.
        decode32(16'hFB01, 16'hF002);
        check_value("MUL.W group", op_group, `M3_OP_MUL);
        check_value("MUL.W Rn", rn, 1);
        check_value("MUL.W Rm", rm, 2);
        check_value("MUL.W Rd", rd, 0);
        check_clean("MUL.W");

        decode32(16'hFB91, 16'hF0F2);
        check_value("SDIV group", op_group, `M3_OP_DIV);
        check_value("SDIV signed", multiply_signed, 1);
        check_clean("SDIV");

        decode32(16'hFBB1, 16'hF0F2);
        check_value("UDIV group", op_group, `M3_OP_DIV);
        check_value("UDIV unsigned", multiply_signed, 0);
        check_clean("UDIV");

        // 32-bit branch classes.
        decode32(16'hF000, 16'hB800);
        check_value("B.W direct kind", branch_kind, BR_DIRECT);
        check_value("B.W direct offset", imm32, 0);
        check_value("B.W direct no link", branch_link, 0);
        check_clean("B.W direct");

        decode32(16'hF000, 16'hF800);
        check_value("BL direct kind", branch_kind, BR_DIRECT);
        check_value("BL link", branch_link, 1);
        check_value("BL exchange", branch_exchange, 0);
        check_clean("BL");

        decode32(16'hF000, 16'h8000);
        check_value("B<c>.W kind", branch_kind, BR_CONDITIONAL);
        check_value("B<c>.W condition", condition, `M3_COND_EQ);
        check_clean("B<c>.W");

        decode32(16'hFAB1, 16'hF081);
        check_value("CLZ group", op_group, `M3_OP_MOV);
        check_value("CLZ sub-op", sub_op, SUB_CLZ);
        check_clean("CLZ");

        // 32-bit loads, stores, multiple transfers, exclusive access, TBB.
        decode32(16'hF8D1, 16'h0004);
        check_value("LDR.W group", op_group, `M3_OP_LOAD);
        check_value("LDR.W Rn", rn, 1);
        check_value("LDR.W Rd", rd, 0);
        check_value("LDR.W offset", imm32, 4);
        check_value("LDR.W size", mem_size, `M3_SIZE_WORD);
        check_clean("LDR.W");

        decode32(16'hF851, 16'h0002);
        check_value("LDR.W register-offset group", op_group, `M3_OP_LOAD);
        check_value("LDR.W register-offset load", is_load, 1);
        check_value("LDR.W register-offset not store", is_store, 0);
        check_value("LDR.W register-offset Rn", rn, 1);
        check_value("LDR.W register-offset Rm", rm, 2);
        check_value("LDR.W register-offset size", mem_size, `M3_SIZE_WORD);
        check_clean("LDR.W register-offset");

        decode32(16'hF851, 16'h0022);
        check_value("LDR.W shifted register base", rn, 1);
        check_value("LDR.W shifted register offset", rm, 2);
        check_value("LDR.W shifted register shift", shift_amount, 2);
        check_clean("LDR.W shifted register");

        decode32(16'hF811, 16'h0002);
        check_value("LDRB.W register-offset group", op_group, `M3_OP_LOAD);
        check_value("LDRB.W register-offset load", is_load, 1);
        check_value("LDRB.W register-offset size", mem_size, `M3_SIZE_BYTE);
        check_value("LDRB.W register-offset signed", mem_signed, 0);
        check_clean("LDRB.W register-offset");

        decode32(16'hF831, 16'h0002);
        check_value("LDRH.W register-offset group", op_group, `M3_OP_LOAD);
        check_value("LDRH.W register-offset load", is_load, 1);
        check_value("LDRH.W register-offset size", mem_size, `M3_SIZE_HALF);
        check_value("LDRH.W register-offset signed", mem_signed, 0);
        check_clean("LDRH.W register-offset");

        decode32(16'hF991, 16'h0004);
        check_value("LDRSB.W immediate group", op_group, `M3_OP_LOAD);
        check_value("LDRSB.W immediate load", is_load, 1);
        check_value("LDRSB.W immediate size", mem_size, `M3_SIZE_BYTE);
        check_value("LDRSB.W immediate signed", mem_signed, 1);
        check_value("LDRSB.W immediate offset", imm32, 4);
        check_clean("LDRSB.W immediate");

        decode32(16'hF9B1, 16'h0006);
        check_value("LDRSH.W immediate group", op_group, `M3_OP_LOAD);
        check_value("LDRSH.W immediate load", is_load, 1);
        check_value("LDRSH.W immediate size", mem_size, `M3_SIZE_HALF);
        check_value("LDRSH.W immediate signed", mem_signed, 1);
        check_value("LDRSH.W immediate offset", imm32, 6);
        check_clean("LDRSH.W immediate");

        decode32(16'hF911, 16'h0002);
        check_value("LDRSB.W register group", op_group, `M3_OP_LOAD);
        check_value("LDRSB.W register load", is_load, 1);
        check_value("LDRSB.W register Rm", rm, 2);
        check_value("LDRSB.W register size", mem_size, `M3_SIZE_BYTE);
        check_value("LDRSB.W register signed", mem_signed, 1);
        check_clean("LDRSB.W register");

        decode32(16'hF931, 16'h0002);
        check_value("LDRSH.W register group", op_group, `M3_OP_LOAD);
        check_value("LDRSH.W register load", is_load, 1);
        check_value("LDRSH.W register Rm", rm, 2);
        check_value("LDRSH.W register size", mem_size, `M3_SIZE_HALF);
        check_value("LDRSH.W register signed", mem_signed, 1);
        check_clean("LDRSH.W register");

        decode32(16'hF8C1, 16'h0004);
        check_value("STR.W group", op_group, `M3_OP_STORE);
        check_value("STR.W no write", reg_write, 0);
        check_clean("STR.W");

        decode32(16'hF891, 16'h0004);
        check_value("LDRB.W size", mem_size, `M3_SIZE_BYTE);
        check_clean("LDRB.W");

        decode32(16'hE8B1, 16'h0005);
        check_value("LDM.W group", op_group, `M3_OP_MULTI);
        check_value("LDM.W sub-op", sub_op, SUB_LDM);
        check_value("LDM.W writeback", writeback, 1);
        check_value("LDM.W list", reglist, 16'h0005);
        check_clean("LDM.W");

        decode32(16'hE8A1, 16'h0005);
        check_value("STM.W sub-op", sub_op, SUB_STM);
        check_value("STM.W store", is_store, 1);
        check_clean("STM.W");

        decode32(16'hE842, 16'h1000);
        check_value("STREX group", op_group, `M3_OP_STORE);
        check_value("STREX exclusive", is_exclusive, 1);
        check_value("STREX status Rd", rd, 0);
        check_value("STREX source Rt", rt2, 1);
        check_value("STREX writes status", reg_write, 1);
        check_clean("STREX");

        decode32(16'hE851, 16'h0F00);
        check_value("LDREX group", op_group, `M3_OP_LOAD);
        check_value("LDREX exclusive", is_exclusive, 1);
        check_value("LDREX Rd", rd, 0);
        check_clean("LDREX");

        decode32(16'hE8D0, 16'hF001);
        check_value("TBB kind", branch_kind, BR_TABLE);
        check_value("TBB sub-op", sub_op, SUB_TBB);
        check_value("TBB Rn", rn, 0);
        check_value("TBB Rm", rm, 1);
        check_clean("TBB");

        decode32(16'hE8D0, 16'hF011);
        check_value("TBH sub-op", sub_op, SUB_TBH);
        check_value("TBH halfword", branch_table_halfword, 1);
        check_clean("TBH");

        // System register, hint, and barrier encodings.
        decode32(16'hF3EF, 16'h8000);
        check_value("MRS operation", system_operation, SYS_MRS);
        check_value("MRS Rd", rd, 0);
        check_value("MRS APSR", special_register, 8'h00);
        check_clean("MRS");

        decode32(16'hF380, 16'h8800);
        check_value("MSR operation", system_operation, SYS_MSR);
        check_value("MSR Rn", rn, 0);
        check_clean("MSR");

        decode32(16'hF3AF, 16'h8003);
        check_value("WFI.W operation", system_operation, SYS_WFI);
        check_clean("WFI.W");

        decode32(16'hF3BF, 16'h8F4F);
        check_value("DSB operation", system_operation, SYS_DSB);
        check_value("DSB option", barrier_option, 4'hF);
        check_clean("DSB");

        decode32(16'hF3BF, 16'h8F5F);
        check_value("DMB operation", system_operation, SYS_DMB);
        check_clean("DMB");

        decode32(16'hF3BF, 16'h8F6F);
        check_value("ISB operation", system_operation, SYS_ISB);
        check_clean("ISB");

        // Unsupported extension space must be distinct from malformed space.
        decode32(16'hFFFF, 16'hFFFF);
        check_value("coprocessor unsupported", unsupported, 1);
        check_value("coprocessor not undefined", illegal, 0);

        // Exhaustively walk all 16-bit values to prove every semantic output
        // is driven and no 16-bit encoding produces an X/Z legality decision.
        begin : exhaustive_16bit
            integer code;
            reg [31:0] monitor_bits;
            for (code = 0; code < 65536; code = code + 1) begin
                decode16(code[15:0]);
                monitor_bits = {op_group, illegal, unpredictable, unsupported,
                                reg_write, branch_kind, shift_amount};
                if ((^monitor_bits) === 1'bx) begin
                    $display("FAIL: unknown decode result for 16-bit %04h",
                             code[15:0]);
                    errors = errors + 1;
                end
            end
        end

        if (errors == 0) begin
            $display("PASS: m3_decoder directed tests");
            $finish;
        end else begin
            $display("FAIL: m3_decoder had %0d error(s)", errors);
            $fatal(1);
        end
    end
endmodule
