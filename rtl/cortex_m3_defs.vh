`ifndef CORTEX_M3_DEFS_VH
`define CORTEX_M3_DEFS_VH

// Primary instruction groups shared by the decoder and execution pipeline.
`define M3_OP_NOP        6'd0
`define M3_OP_MOV        6'd1
`define M3_OP_ADD        6'd2
`define M3_OP_SUB        6'd3
`define M3_OP_AND        6'd4
`define M3_OP_ORR        6'd5
`define M3_OP_EOR        6'd6
`define M3_OP_ADC        6'd7
`define M3_OP_SBC        6'd8
`define M3_OP_RSB        6'd9
`define M3_OP_CMP        6'd10
`define M3_OP_TST        6'd11
`define M3_OP_MUL        6'd12
`define M3_OP_DIV        6'd13
`define M3_OP_LSL        6'd14
`define M3_OP_LSR        6'd15
`define M3_OP_ASR        6'd16
`define M3_OP_ROR        6'd17
`define M3_OP_LOAD       6'd18
`define M3_OP_STORE      6'd19
`define M3_OP_MULTI      6'd20
`define M3_OP_BRANCH     6'd21
`define M3_OP_EXCEPTION  6'd22
`define M3_OP_SYSTEM     6'd23
`define M3_OP_UNDEFINED  6'd24

// Condition codes use the ARMv7-M four-bit encoding.
`define M3_COND_EQ      4'd0
`define M3_COND_NE      4'd1
`define M3_COND_CS      4'd2
`define M3_COND_CC      4'd3
`define M3_COND_MI      4'd4
`define M3_COND_PL      4'd5
`define M3_COND_VS      4'd6
`define M3_COND_VC      4'd7
`define M3_COND_HI      4'd8
`define M3_COND_LS      4'd9
`define M3_COND_GE      4'd10
`define M3_COND_LT      4'd11
`define M3_COND_GT      4'd12
`define M3_COND_LE      4'd13
`define M3_COND_AL      4'd14

// Access sizes used by the address and memory-control logic.
`define M3_SIZE_BYTE    2'd0
`define M3_SIZE_HALF    2'd1
`define M3_SIZE_WORD    2'd2

// The low nibble of EXC_RETURN identifies the return stack and mode.
`define M3_EXC_RETURN_HANDLER_MSP 32'hFFFF_FFF1
`define M3_EXC_RETURN_THREAD_MSP  32'hFFFF_FFF9
`define M3_EXC_RETURN_THREAD_PSP  32'hFFFF_FFFD

`endif
