`timescale 1ns/1ps

// Educational ARMv7-M Flash Patch and Breakpoint unit.
//
// This implementation reports FPB version 2 with four instruction-address
// comparators. A comparator can generate a halfword-granular breakpoint or
// remap a Code-region instruction word into the SRAM remap window.
module m3_fpb (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        write_enable,
    input  wire [11:0] register_offset,
    input  wire [31:0] write_data,
    input  wire [3:0]  write_strobes,
    output reg  [31:0] read_data,

    input  wire [31:0] fetch_address,
    output reg         breakpoint_valid,
    output reg  [31:0] breakpoint_address,
    output reg         remap_valid,
    output reg  [31:0] remap_address
);
    localparam integer COMPARATOR_COUNT = 4;

    reg        enable_q;
    reg [23:0] remap_base_q; // FP_REMAP[28:5]
    reg [31:0] comparator_q [0:COMPARATOR_COUNT-1];
    integer check_index;

    wire [31:0] control_read_value = {
        4'h1,             // REV: FPB version 2
        13'b0,
        3'b0,             // NUM_CODE[6:4]
        4'b0,             // NUM_LIT
        COMPARATOR_COUNT[3:0],
        2'b00,
        1'b0,             // KEY reads as zero
        enable_q
    };

    wire [31:0] remap_read_value = {
        2'b00,
        1'b1,             // RMPSPT: remapping supported
        remap_base_q,
        5'b0
    };

    wire [31:0] full_remap_base = {
        2'b00,
        1'b1,
        remap_base_q,
        5'b0
    };

    function [31:0] merge_write_strobes;
        input [31:0] old_value;
        input [31:0] new_value;
        input [3:0]  strobes;
        begin
            merge_write_strobes = old_value;
            if (strobes[0]) merge_write_strobes[7:0]   = new_value[7:0];
            if (strobes[1]) merge_write_strobes[15:8]  = new_value[15:8];
            if (strobes[2]) merge_write_strobes[23:16] = new_value[23:16];
            if (strobes[3]) merge_write_strobes[31:24] = new_value[31:24];
        end
    endfunction

    function [31:0] comparator_address;
        input [31:0] comparator_value;
        begin
            if (comparator_value[0]) begin
                // BE=1: version-2 breakpoint address, halfword aligned.
                comparator_address = {comparator_value[31:1], 1'b0};
            end else if (comparator_value[31]) begin
                // BE=0, FE=1: word-aligned Code-region remap address.
                comparator_address = {
                    3'b000,
                    comparator_value[28:2],
                    2'b00
                };
            end else begin
                comparator_address = 32'b0;
            end
        end
    endfunction

    always @(
        register_offset or control_read_value or remap_read_value or
        comparator_q[0] or comparator_q[1] or
        comparator_q[2] or comparator_q[3] or
        enable_q or remap_base_q
    ) begin
        case (register_offset)
            12'h000: read_data = control_read_value;
            12'h004: read_data = remap_read_value;
            12'h008: read_data = comparator_q[0];
            12'h00C: read_data = comparator_q[1];
            12'h010: read_data = comparator_q[2];
            12'h014: read_data = comparator_q[3];
            default: read_data = 32'b0;
        endcase
    end

    // Lowest-numbered matching breakpoint wins. Remap is considered only
    // after breakpoint detection so debug entry is not bypassed by a patch.
    always @(
        fetch_address or enable_q or
        comparator_q[0] or comparator_q[1] or
        comparator_q[2] or comparator_q[3] or
        remap_base_q or full_remap_base
    ) begin
        breakpoint_valid = 1'b0;
        breakpoint_address = 32'b0;
        remap_valid = 1'b0;
        remap_address = 32'b0;

        if (enable_q) begin
            for (check_index = 0;
                 check_index < COMPARATOR_COUNT;
                 check_index = check_index + 1) begin
                if (comparator_q[check_index][0] &&
                    (fetch_address[31:1] ==
                     comparator_q[check_index][31:1]) &&
                    !breakpoint_valid) begin
                    breakpoint_valid = 1'b1;
                    breakpoint_address = {
                        comparator_q[check_index][31:1], 1'b0
                    };
                end

                if (!comparator_q[check_index][0] &&
                    comparator_q[check_index][31] &&
                    (fetch_address[31:29] == 3'b000) &&
                    ((fetch_address & 32'hFFFF_FFFC) ==
                     comparator_address(comparator_q[check_index])) &&
                    !remap_valid) begin
                    remap_valid = 1'b1;
                    remap_address = full_remap_base +
                                    (check_index * 4);
                end
            end
        end
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            enable_q       <= 1'b0;
            remap_base_q   <= 24'b0;
            comparator_q[0] <= 32'b0;
            comparator_q[1] <= 32'b0;
            comparator_q[2] <= 32'b0;
            comparator_q[3] <= 32'b0;
        end else if (write_enable) begin
            case (register_offset)
                12'h000: begin
                    // FP_CTRL writes require KEY=1. All other fields are RO.
                    if (write_strobes[0] && write_data[1])
                        enable_q <= write_data[0];
                end
                12'h004: begin
                    // FP_REMAP[28:5] is packed into a 24-bit internal word.
                    if (write_strobes[0])
                        remap_base_q[2:0] <= write_data[7:5];
                    if (write_strobes[1])
                        remap_base_q[10:3] <= write_data[15:8];
                    if (write_strobes[2])
                        remap_base_q[18:11] <= write_data[23:16];
                    if (write_strobes[3])
                        remap_base_q[23:19] <= write_data[28:24];
                end
                12'h008: comparator_q[0] <=
                    merge_write_strobes(comparator_q[0],
                                        write_data, write_strobes);
                12'h00C: comparator_q[1] <=
                    merge_write_strobes(comparator_q[1],
                                        write_data, write_strobes);
                12'h010: comparator_q[2] <=
                    merge_write_strobes(comparator_q[2],
                                        write_data, write_strobes);
                12'h014: comparator_q[3] <=
                    merge_write_strobes(comparator_q[3],
                                        write_data, write_strobes);
                default: begin end
            endcase
        end
    end
endmodule
