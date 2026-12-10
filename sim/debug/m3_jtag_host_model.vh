// JTAG host-side pin model for tb_m3_swj_dp.
//
// The including testbench provides tck, tms, tdi, and tdo.

`ifdef SWD_HARDWARE_TIMING
localparam integer JTAG_HALF_PERIOD = 5000;
`else
localparam integer JTAG_HALF_PERIOD = 40;
`endif

task jtag_cycle;
    input  host_tms;
    input  host_tdi;
    output sampled_tdo;
    begin
        tms = host_tms;
        tdi = host_tdi;
        #(JTAG_HALF_PERIOD);
        tck = 1'b1;
        #(JTAG_HALF_PERIOD);
        sampled_tdo = tdo;
        tck = 1'b0;
        #(JTAG_HALF_PERIOD);
    end
endtask

task jtag_reset;
    integer index;
    reg sampled_tdo;
    begin
        for (index = 0; index < 6; index = index + 1)
            jtag_cycle(1'b1, 1'b0, sampled_tdo);
    end
endtask

task jtag_scan_ir;
    input [3:0] instruction;
    output [3:0] captured_ir;
    integer index;
    reg sampled_tdo;
    begin
        // Assume Run-Test/Idle.
        jtag_cycle(1'b1, 1'b0, sampled_tdo); // Select-DR
        jtag_cycle(1'b1, 1'b0, sampled_tdo); // Select-IR
        jtag_cycle(1'b0, 1'b0, sampled_tdo); // Capture-IR
        jtag_cycle(1'b0, 1'b0, sampled_tdo); // Shift-IR
        for (index = 0; index < 4; index = index + 1)
            jtag_cycle(index == 3, instruction[index], captured_ir[index]);
        jtag_cycle(1'b1, 1'b0, sampled_tdo); // Exit1-IR -> Update-IR
        jtag_cycle(1'b0, 1'b0, sampled_tdo); // Update-IR -> Run-Test/Idle
    end
endtask

task jtag_scan_dr;
    input integer width;
    input [34:0] input_word;
    output [34:0] output_word;
    integer index;
    reg sampled_tdo;
    begin
        // Assume Run-Test/Idle.
        jtag_cycle(1'b1, 1'b0, sampled_tdo); // Select-DR
        jtag_cycle(1'b0, 1'b0, sampled_tdo); // Capture-DR
        jtag_cycle(1'b0, 1'b0, sampled_tdo); // Shift-DR
        output_word = 35'b0;
        for (index = 0; index < width; index = index + 1) begin
            jtag_cycle(index == (width - 1),
                       input_word[index], sampled_tdo);
            output_word[index] = sampled_tdo;
        end
        jtag_cycle(1'b1, 1'b0, sampled_tdo); // Exit1-DR -> Update-DR
        jtag_cycle(1'b0, 1'b0, sampled_tdo); // Update-DR -> Run-Test/Idle
    end
endtask

task jtag_dp_read;
    input [1:0] address;
    output [31:0] value;
    reg [34:0] scan_input;
    reg [34:0] scan_output;
    begin
        scan_input = {address[1], address[0], 1'b1, 32'b0};
        jtag_scan_dr(35, scan_input, scan_output);
        jtag_scan_dr(35, scan_input, scan_output);
        value = scan_output[31:0];
    end
endtask

task jtag_dp_write;
    input [1:0] address;
    input [31:0] value;
    reg [34:0] scan_input;
    reg [34:0] scan_output;
    begin
        scan_input = {address[1], address[0], 1'b0, value};
        jtag_scan_dr(35, scan_input, scan_output);
    end
endtask

task jtag_ap_write;
    input [1:0] address;
    input [31:0] value;
    reg [34:0] scan_input;
    reg [34:0] scan_output;
    integer index;
    begin
        scan_input = {address[1], address[0], 1'b0, value};
        jtag_scan_dr(35, scan_input, scan_output);
        for (index = 0; index < 12; index = index + 1)
            jtag_cycle(1'b0, 1'b0, scan_output[0]);
    end
endtask

task jtag_ap_read;
    input [1:0] address;
    output [31:0] value;
    reg [34:0] scan_input;
    reg [34:0] scan_output;
    integer index;
    begin
        scan_input = {address[1], address[0], 1'b1, 32'b0};
        jtag_scan_dr(35, scan_input, scan_output);
        for (index = 0; index < 12; index = index + 1)
            jtag_cycle(1'b0, 1'b0, scan_output[0]);
        jtag_scan_dr(35, scan_input, scan_output);
        value = scan_output[31:0];
    end
endtask
