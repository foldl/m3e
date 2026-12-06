// Shared architectural encoding constants.
//
// This file is included inside a module body so each module receives ordinary
// Verilog-2005 localparams. It intentionally has no include guard: multiple
// modules in one compilation each need their own local declarations.

localparam [4:0] M3_ALU_ADD  = 5'd0;
localparam [4:0] M3_ALU_SUB  = 5'd1;
localparam [4:0] M3_ALU_ADC  = 5'd2;
localparam [4:0] M3_ALU_SBC  = 5'd3;
localparam [4:0] M3_ALU_RSB  = 5'd4;
localparam [4:0] M3_ALU_AND  = 5'd5;
localparam [4:0] M3_ALU_ORR  = 5'd6;
localparam [4:0] M3_ALU_EOR  = 5'd7;
localparam [4:0] M3_ALU_MOV  = 5'd8;
localparam [4:0] M3_ALU_MVN  = 5'd9;
localparam [4:0] M3_ALU_CMP  = 5'd10;
localparam [4:0] M3_ALU_CMN  = 5'd11;
localparam [4:0] M3_ALU_TST  = 5'd12;
localparam [4:0] M3_ALU_BIC  = 5'd13;
localparam [4:0] M3_ALU_ORN  = 5'd14;
localparam [4:0] M3_ALU_PASS = 5'd15;

localparam [1:0] M3_SHIFT_LSL = 2'd0;
localparam [1:0] M3_SHIFT_LSR = 2'd1;
localparam [1:0] M3_SHIFT_ASR = 2'd2;
localparam [1:0] M3_SHIFT_ROR = 2'd3;

localparam [7:0] M3_SUB_NONE      = 8'h00;
localparam [7:0] M3_SUB_MOV_REG   = 8'h01;
localparam [7:0] M3_SUB_MOV_IMM   = 8'h02;
localparam [7:0] M3_SUB_MVN       = 8'h03;
localparam [7:0] M3_SUB_MOV_SHIFT = 8'h04;
localparam [7:0] M3_SUB_RRX       = 8'h05;
localparam [7:0] M3_SUB_SXTB      = 8'h06;
localparam [7:0] M3_SUB_SXTH      = 8'h07;
localparam [7:0] M3_SUB_UXTB      = 8'h08;
localparam [7:0] M3_SUB_UXTH      = 8'h09;
localparam [7:0] M3_SUB_REV       = 8'h0A;
localparam [7:0] M3_SUB_REV16     = 8'h0B;
localparam [7:0] M3_SUB_REVSH     = 8'h0C;
localparam [7:0] M3_SUB_RBIT      = 8'h0D;
localparam [7:0] M3_SUB_CLZ       = 8'h0E;
localparam [7:0] M3_SUB_BFC       = 8'h0F;
localparam [7:0] M3_SUB_BFI       = 8'h10;
localparam [7:0] M3_SUB_SBFX      = 8'h11;
localparam [7:0] M3_SUB_UBFX      = 8'h12;
localparam [7:0] M3_SUB_SSAT      = 8'h13;
localparam [7:0] M3_SUB_USAT      = 8'h14;
localparam [7:0] M3_SUB_MLA       = 8'h15;
localparam [7:0] M3_SUB_MLS       = 8'h16;
localparam [7:0] M3_SUB_MOVW      = 8'h17;
localparam [7:0] M3_SUB_MOVT      = 8'h18;
localparam [7:0] M3_SUB_ADR       = 8'h19;
localparam [7:0] M3_SUB_PUSH      = 8'h1A;
localparam [7:0] M3_SUB_POP       = 8'h1B;
localparam [7:0] M3_SUB_LDM       = 8'h1C;
localparam [7:0] M3_SUB_STM       = 8'h1D;
localparam [7:0] M3_SUB_LDRD      = 8'h1E;
localparam [7:0] M3_SUB_STRD      = 8'h1F;
localparam [7:0] M3_SUB_TBB       = 8'h20;
localparam [7:0] M3_SUB_TBH       = 8'h21;
localparam [7:0] M3_SUB_SMULL     = 8'h22;
localparam [7:0] M3_SUB_UMULL     = 8'h23;
localparam [7:0] M3_SUB_SMLAL     = 8'h24;
localparam [7:0] M3_SUB_UMLAL     = 8'h25;
localparam [7:0] M3_SUB_CMN       = 8'h26;
localparam [7:0] M3_SUB_TEQ       = 8'h27;

localparam [2:0] M3_BR_NONE        = 3'd0;
localparam [2:0] M3_BR_DIRECT      = 3'd1;
localparam [2:0] M3_BR_CONDITIONAL = 3'd2;
localparam [2:0] M3_BR_CBZ         = 3'd3;
localparam [2:0] M3_BR_CBNZ        = 3'd4;
localparam [2:0] M3_BR_REGISTER    = 3'd5;
localparam [2:0] M3_BR_TABLE       = 3'd6;

localparam [7:0] M3_SYS_NONE  = 8'h00;
localparam [7:0] M3_SYS_SVC   = 8'h01;
localparam [7:0] M3_SYS_BKPT  = 8'h02;
localparam [7:0] M3_SYS_MRS   = 8'h03;
localparam [7:0] M3_SYS_MSR   = 8'h04;
localparam [7:0] M3_SYS_CPS   = 8'h05;
localparam [7:0] M3_SYS_NOP   = 8'h06;
localparam [7:0] M3_SYS_YIELD = 8'h07;
localparam [7:0] M3_SYS_WFE   = 8'h08;
localparam [7:0] M3_SYS_WFI   = 8'h09;
localparam [7:0] M3_SYS_SEV   = 8'h0A;
localparam [7:0] M3_SYS_DSB   = 8'h0B;
localparam [7:0] M3_SYS_DMB   = 8'h0C;
localparam [7:0] M3_SYS_ISB   = 8'h0D;
localparam [7:0] M3_SYS_CLREX = 8'h0E;
localparam [7:0] M3_SYS_UDF   = 8'h0F;

localparam [1:0] M3_ADDR_INCREMENT_AFTER  = 2'd0;
localparam [1:0] M3_ADDR_DECREMENT_BEFORE = 2'd1;
