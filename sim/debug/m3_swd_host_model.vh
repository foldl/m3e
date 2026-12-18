// SWD host-side pin model for tb_m3_swj_dp.
//
// The including testbench provides swclk, swdio, swdio_oe, and swdio_drive.

`ifdef SWD_HARDWARE_TIMING
localparam integer SWD_HALF_PERIOD = 5000;
localparam integer SWD_DATA_SETUP = 200;
`else
localparam integer SWD_HALF_PERIOD = 80;
localparam integer SWD_DATA_SETUP = 20;
`endif

task swd_cycle;
    input       host_drive;
    input       host_value;
    output      sampled_value;
    begin
`ifdef SWD_LATE_DATA
        swclk = 1'b0;
        #(SWD_HALF_PERIOD - SWD_DATA_SETUP);
        swdio_oe = host_drive;
        swdio_drive = host_value;
        #(SWD_DATA_SETUP);
        swclk = 1'b1;
        #(SWD_HALF_PERIOD);
        sampled_value = swdio;
        swclk = 1'b0;
        #(SWD_HALF_PERIOD);
`else
        swdio_oe = host_drive;
        swdio_drive = host_value;
        #(SWD_HALF_PERIOD);
        swclk = 1'b1;
        #(SWD_HALF_PERIOD);
        sampled_value = swdio;
        swclk = 1'b0;
        #(SWD_HALF_PERIOD);
`endif
    end
endtask

task swd_idle;
    input integer cycles;
    integer index;
    reg sampled_value;
    begin
        for (index = 0; index < cycles; index = index + 1)
            swd_cycle(1'b1, 1'b0, sampled_value);
    end
endtask

task swd_line_reset_cycles;
    input integer cycles;
    integer index;
    reg sampled_value;
    begin
        for (index = 0; index < cycles; index = index + 1)
            swd_cycle(1'b1, 1'b1, sampled_value);
    end
endtask

task swd_line_reset_no_delimiter;
    begin
        swd_line_reset_cycles(50);
    end
endtask

task swd_line_reset;
    reg sampled_value;
    begin
        swd_line_reset_no_delimiter;
        // SWD requires a low delimiter after the reset-high run before a
        // request whose first bit is high.
        swd_cycle(1'b1, 1'b0, sampled_value);
    end
endtask

task swd_jtag_to_swd;
    integer index;
    reg sampled_value;
    reg [15:0] reset_sequence;
    begin
        reset_sequence = 16'hE79E;
        for (index = 0; index < 16; index = index + 1)
            swd_cycle(1'b1, reset_sequence[index], sampled_value);
    end
endtask

task swd_transfer;
    input        ap_access;
    input        is_write;
    input [1:0]  address;
    input [31:0] write_data;
    input        corrupt_request_parity;
    output [2:0] ack;
    output [31:0] read_data;
    output       parity_ok;
    integer bit_index;
    reg [7:0] request;
    reg sampled_value;
    reg [31:0] shifted_data;
    reg received_parity;
    begin
        request[0] = 1'b1;
        request[1] = ap_access;
        request[2] = ~is_write;
        request[3] = address[0];
        request[4] = address[1];
        request[5] = ^{ap_access, ~is_write, address[0], address[1]};
        request[6] = 1'b0;
        request[7] = 1'b1;
        if (corrupt_request_parity)
            request[5] = ~request[5];

        for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1)
            swd_cycle(1'b1, request[bit_index], sampled_value);

        // Release SWDIO for the one-cycle turnaround, then sample ACK.
        swd_cycle(1'b0, 1'b0, sampled_value);
        for (bit_index = 0; bit_index < 3; bit_index = bit_index + 1) begin
            swd_cycle(1'b0, 1'b0, sampled_value);
            ack[bit_index] = sampled_value;
        end

        read_data = 32'b0;
        parity_ok = 1'b1;
        if (ack == 3'b001) begin
            if (is_write) begin
                // CMSIS-DAP inserts one turnaround cycle after ACK before
                // driving WDATA.
                swd_cycle(1'b0, 1'b0, sampled_value);
                for (bit_index = 0; bit_index < 32;
                     bit_index = bit_index + 1)
                    swd_cycle(1'b1, write_data[bit_index], sampled_value);
                swd_cycle(1'b1, ^write_data, sampled_value);
            end else begin
                shifted_data = 32'b0;
                for (bit_index = 0; bit_index < 32;
                     bit_index = bit_index + 1) begin
                    swd_cycle(1'b0, 1'b0, sampled_value);
                    shifted_data[bit_index] = sampled_value;
                end
                swd_cycle(1'b0, 1'b0, received_parity);
                read_data = shifted_data;
                parity_ok = (^{shifted_data, received_parity} == 1'b0);
                // CMSIS-DAP releases SWDIO for a turnaround after read data.
                swd_cycle(1'b0, 1'b0, sampled_value);
            end
            swd_idle(2);
        end else begin
            // Leave ACK state and return to idle. WAIT/FAULT sends no data.
            swd_cycle(1'b0, 1'b0, sampled_value);
            swd_idle(2);
        end
    end
endtask

task swd_dp_write;
    input [1:0] address;
    input [31:0] value;
    reg [2:0] ack;
    reg [31:0] ignored_data;
    reg parity_ok;
    begin
        swd_transfer(1'b0, 1'b1, address, value, 1'b0,
                     ack, ignored_data, parity_ok);
        if (ack != 3'b001)
            $display("FAIL: SWD DP write ACK expected=001 actual=%b", ack);
    end
endtask

task swd_dp_read;
    input [1:0] address;
    output [31:0] value;
    output [2:0] ack;
    reg parity_ok;
    begin
        swd_transfer(1'b0, 1'b0, address, 32'b0, 1'b0,
                     ack, value, parity_ok);
        if (!parity_ok) begin
            $display("FAIL: SWD DP read parity address=%0d", address);
            failures = failures + 1;
        end
    end
endtask

task swd_ap_write;
    input [1:0] address;
    input [31:0] value;
    output [2:0] ack;
    reg [31:0] ignored_data;
    reg parity_ok;
    begin
        swd_transfer(1'b1, 1'b1, address, value, 1'b0,
                     ack, ignored_data, parity_ok);
    end
endtask

task swd_ap_read_poll;
    input [1:0] address;
    output [31:0] value;
    output [2:0] final_ack;
    integer attempts;
    reg [2:0] ack;
    reg parity_ok;
    reg [31:0] current_value;
    begin
        current_value = 32'b0;
        final_ack = 3'b010;
        for (attempts = 0; attempts < 40; attempts = attempts + 1) begin
            swd_transfer(1'b1, 1'b0, address, 32'b0, 1'b0,
                         ack, current_value, parity_ok);
            final_ack = ack;
            if (ack != 3'b010) begin
                value = current_value;
                if (!parity_ok) begin
                    $display("FAIL: SWD AP read parity address=%0d",
                             address);
                    failures = failures + 1;
                end
                attempts = 40;
            end else begin
                swd_idle(3);
            end
        end
        if (final_ack == 3'b010)
            value = current_value;
    end
endtask
