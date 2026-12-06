`timescale 1ns/1ps

// System-debug register window for the DWT and FPB.
//
// The core uses this wrapper for CPU PPB accesses at:
//   DWT: 0xE0001000-0xE0001FFF
//   FPB: 0xE0002000-0xE0002FFF
// Debug-transport accesses can use the same interface when routed through the
// SoC's system-debug APB path.
module m3_system_debug (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        write_enable,
    input  wire        read_enable,
    input  wire [31:0] address,
    input  wire [31:0] write_data,
    input  wire [3:0]  write_strobes,
    output wire [31:0] read_data,

    input  wire        core_running,
    input  wire        core_halted,
    input  wire        instruction_retire,
    input  wire [31:0] instruction_pc,
    input  wire        data_access,
    input  wire        data_write,
    input  wire [31:0] data_address,
    input  wire [1:0]  data_size,
    input  wire [31:0] data_value,

    input  wire [31:0] fetch_address,

    output wire        watchpoint_request,
    output wire [31:0] watchpoint_pc,
    output wire        dwt_event_valid,
    output wire [2:0]  dwt_event_kind,
    output wire [31:0] dwt_event_pc,
    output wire [31:0] dwt_event_address,
    output wire [31:0] dwt_event_data,

    output wire        fpb_breakpoint_valid,
    output wire [31:0] fpb_breakpoint_address,
    output wire        fpb_remap_valid,
    output wire [31:0] fpb_remap_address
);
    wire dwt_select =
        (address[31:12] == 20'hE0001);
    wire fpb_select =
        (address[31:12] == 20'hE0002);

    wire [31:0] dwt_read_data;
    wire [31:0] fpb_read_data;

    assign read_data = dwt_select ? dwt_read_data :
                       fpb_select ? fpb_read_data : 32'b0;

    m3_dwt dwt (
        .clk(clk),
        .reset_n(reset_n),
        .write_enable(write_enable && dwt_select),
        .read_enable(read_enable && dwt_select),
        .register_offset(address[11:0]),
        .write_data(write_data),
        .write_strobes(write_strobes),
        .read_data(dwt_read_data),
        .core_running(core_running),
        .core_halted(core_halted),
        .instruction_retire(instruction_retire),
        .instruction_pc(instruction_pc),
        .data_access(data_access),
        .data_write(data_write),
        .data_address(data_address),
        .data_size(data_size),
        .data_value(data_value),
        .watchpoint_request(watchpoint_request),
        .watchpoint_pc(watchpoint_pc),
        .event_valid(dwt_event_valid),
        .event_kind(dwt_event_kind),
        .event_pc(dwt_event_pc),
        .event_address(dwt_event_address),
        .event_data(dwt_event_data)
    );

    m3_fpb fpb (
        .clk(clk),
        .reset_n(reset_n),
        .write_enable(write_enable && fpb_select),
        .register_offset(address[11:0]),
        .write_data(write_data),
        .write_strobes(write_strobes),
        .read_data(fpb_read_data),
        .fetch_address(fetch_address),
        .breakpoint_valid(fpb_breakpoint_valid),
        .breakpoint_address(fpb_breakpoint_address),
        .remap_valid(fpb_remap_valid),
        .remap_address(fpb_remap_address)
    );
endmodule
