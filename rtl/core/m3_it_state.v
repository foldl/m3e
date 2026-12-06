`timescale 1ns/1ps

// ARMv7-M ITSTATE helpers.
//
// ITSTATE[7:4] selects the condition for the current instruction.
// ITSTATE[4:0] records the remaining block length and whether each remaining
// condition is Then or Else. Every normally completed IT instruction shifts
// the low five bits left by one.
module m3_it_state (
    input  wire [7:0] it_state,
    input  wire       flag_n,
    input  wire       flag_z,
    input  wire       flag_c,
    input  wire       flag_v,

    output wire [3:0] current_condition,
    output wire       in_it_block,
    output wire       last_in_it_block,
    output wire       condition_passed,
    output wire [7:0] next_it_state
);
    wire condition_n;
    wire condition_z;
    wire condition_c;
    wire condition_v;
    reg  base_condition;
    wire invert_condition;

    assign in_it_block = (it_state[3:0] != 4'b0000);
    assign current_condition = in_it_block ? it_state[7:4] : 4'b1110;

    // This mirrors ARM ConditionPassed(): evaluate condition[3:1], then
    // invert when condition[0] is one, except for the reserved 1111 code.
    always @* begin
        case (current_condition[3:1])
            3'b000: base_condition = flag_z;
            3'b001: base_condition = flag_c;
            3'b010: base_condition = flag_n;
            3'b011: base_condition = flag_v;
            3'b100: base_condition = flag_c && !flag_z;
            3'b101: base_condition = (flag_n == flag_v);
            3'b110: base_condition = (flag_n == flag_v) && !flag_z;
            default: base_condition = 1'b1;
        endcase
    end

    assign invert_condition =
        current_condition[0] && (current_condition != 4'b1111);
    assign condition_passed = invert_condition
                            ? !base_condition
                            : base_condition;

    // A value of three low zeros means the current instruction was the last
    // member of the block. Otherwise only IT[4:0] advances.
    assign last_in_it_block = in_it_block && (it_state[2:0] == 3'b000);
    assign next_it_state = last_in_it_block
                         ? 8'b0000_0000
                         : {it_state[7:5], it_state[4:0] << 1};
endmodule

