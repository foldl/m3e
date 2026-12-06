`timescale 1ns/1ps

// Address generation for single-register load/store instructions.
//
// The core performs the memory handshake in its execution controller. This
// module only computes the effective address, the optional base writeback,
// and the alignment indication needed by the memory subsystem.
module m3_address_unit (
    input  wire [31:0] base,
    input  wire [31:0] offset,
    input  wire        add_offset,
    input  wire        pre_index,
    input  wire        writeback,
    input  wire [1:0]  access_size,

    output wire [31:0] effective_address,
    output wire [31:0] base_writeback,
    output wire        alignment_fault,
    output wire [1:0]  byte_lane_offset
);
    wire [31:0] offset_address;
    wire [31:0] post_index_address;

    assign offset_address = add_offset
                          ? (base + offset)
                          : (base - offset);

    // A post-indexed access uses the original base as its effective address
    // and stores the calculated address back into the base register.
    assign effective_address = pre_index ? offset_address : base;
    assign post_index_address = offset_address;
    assign base_writeback = writeback ? post_index_address : base;

    // Cortex-M3 can support unaligned accesses, but the initial pipeline
    // exposes this indication so the memory controller can split or fault.
    assign alignment_fault =
        (access_size == 2'd1 && effective_address[0]) ||
        (access_size == 2'd2 && (effective_address[1:0] != 2'b00));

    assign byte_lane_offset = effective_address[1:0];
endmodule

