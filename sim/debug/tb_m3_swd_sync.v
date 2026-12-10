`timescale 1ns/1ps

module tb_m3_swd_sync;
    localparam [31:0] EXPECTED_DPIDR = 32'h2BA0_1477;
    localparam [2:0]  ACK_OK         = 3'b001;

    reg clk;
    reg reset_n;

    reg swclk;
    wire swdio;
    reg swdio_oe;
    reg swdio_drive;

    wire m_apb_psel;
    wire m_apb_penable;
    wire m_apb_pwrite;
    wire [31:0] m_apb_paddr;
    wire [31:0] m_apb_pwdata;
    wire [3:0] m_apb_pstrb;
    wire m_apb_pready;
    wire [31:0] m_apb_prdata;
    wire m_apb_pslverr;
    wire ap_busy;
    wire [7:0] debug_state;
    wire apb_wait_seen;
    wire apb_access_seen;

    reg [31:0] read_value;
    reg [2:0] ack;
    reg sampled_value;
    integer failures;
    integer index;

    assign swdio = swdio_oe ? swdio_drive : 1'bz;
    pullup (swdio);

`ifdef SWD_HARDWARE_TIMING
    always #37 clk = ~clk;
`else
    always #5 clk = ~clk;
`endif

    m3_swj_dp dut (
        .clk(clk),
        .reset_n(reset_n),
        .swclk(swclk),
        .swdio(swdio),
        .tck(1'b0),
        .tms(1'b0),
        .tdi(1'b0),
        .tdo(),
        .m_apb_psel(m_apb_psel),
        .m_apb_penable(m_apb_penable),
        .m_apb_pwrite(m_apb_pwrite),
        .m_apb_paddr(m_apb_paddr),
        .m_apb_pwdata(m_apb_pwdata),
        .m_apb_pstrb(m_apb_pstrb),
        .m_apb_pready(m_apb_pready),
        .m_apb_prdata(m_apb_prdata),
        .m_apb_pslverr(m_apb_pslverr),
        .ap_busy(ap_busy),
        .debug_state(debug_state)
    );

    m3_dap_apb_memory #(
        .WAIT_CYCLES(1)
    ) apb_memory (
        .clk(clk),
        .reset_n(reset_n),
        .psel(m_apb_psel),
        .penable(m_apb_penable),
        .pwrite(m_apb_pwrite),
        .paddr(m_apb_paddr),
        .pwdata(m_apb_pwdata),
        .pstrb(m_apb_pstrb),
        .stall(1'b0),
        .pready(m_apb_pready),
        .prdata(m_apb_prdata),
        .pslverr(m_apb_pslverr),
        .wait_seen(apb_wait_seen),
        .access_seen(apb_access_seen)
    );

    `include "m3_swd_host_model.vh"

    task expect_dpidr;
        input [255:0] label;
        begin
            swd_dp_read(2'd0, read_value, ack);
            if (ack !== ACK_OK) begin
                $display("FAIL: %0s ACK=%b", label, ack);
                failures = failures + 1;
            end
            if (read_value !== EXPECTED_DPIDR) begin
                $display("FAIL: %0s DPIDR=%08h", label, read_value);
                failures = failures + 1;
            end
            if (ack !== ACK_OK || read_value !== EXPECTED_DPIDR)
                $display(
                    "STATE phase=%0d check=%b ignore=%b count=%0d shift=%02h",
                    dut.swd_phase_q, dut.swd_switch_check_q,
                    dut.swd_switch_ignore_q, dut.swd_switch_count_q,
                    dut.swd_shift_q);
        end
    endtask

    task idle_high;
        input integer cycles;
        integer count;
        begin
            for (count = 0; count < cycles; count = count + 1)
                swd_cycle(1'b1, 1'b1, sampled_value);
        end
    endtask

    task idle_low;
        input integer cycles;
        integer count;
        begin
            for (count = 0; count < cycles; count = count + 1)
                swd_cycle(1'b1, 1'b0, sampled_value);
        end
    endtask

    task alternating_noise;
        input integer cycles;
        integer count;
        begin
            for (count = 0; count < cycles; count = count + 1)
                swd_cycle(1'b1, count[0], sampled_value);
        end
    endtask

    task jlink_cycle_checked;
        input host_drive;
        input host_value;
        reg cycle_sample;
        begin
            swd_cycle(host_drive, host_value, cycle_sample);
            if (dut.swd_oe_q) begin
                $display(
                    "FAIL: J-Link startup falsely selected as request: value=%b",
                    host_value);
                failures = failures + 1;
            end
        end
    endtask

    task jlink_idle_checked;
        input integer cycles;
        input value;
        integer count;
        begin
            for (count = 0; count < cycles; count = count + 1)
                jlink_cycle_checked(1'b1, value);
        end
    endtask

    task jlink_startup_prefix;
        begin
            // Captured J-Link startup:
            //   line reset, JTAG-to-SWD switch, line reset, pulse train,
            //   final line reset, then a 16-clock low idle period.
            jlink_idle_checked(56, 1'b1);
            jlink_idle_checked(1, 1'b0);
            jlink_idle_checked(4, 1'b1);
            jlink_idle_checked(2, 1'b0);
            jlink_idle_checked(4, 1'b1);
            jlink_idle_checked(2, 1'b0);
            jlink_idle_checked(59, 1'b1);
            jlink_idle_checked(1, 1'b0);
            jlink_idle_checked(2, 1'b1);
            jlink_idle_checked(1, 1'b0);
            jlink_idle_checked(2, 1'b1);
            jlink_idle_checked(1, 1'b0);
            jlink_idle_checked(2, 1'b1);
            jlink_idle_checked(1, 1'b0);
            jlink_idle_checked(2, 1'b1);
            jlink_idle_checked(1, 1'b0);
            jlink_idle_checked(59, 1'b1);
            jlink_idle_checked(16, 1'b0);
        end
    endtask

    task check_bit;
        input expected;
        input actual;
        input [255:0] label;
        begin
            if (expected !== actual) begin
                $display("FAIL: %0s expected=%b actual=%b",
                         label, expected, actual);
                failures = failures + 1;
            end
        end
    endtask

    task switch_prefix;
        input integer bits;
        integer count;
        reg [15:0] sequence;
        begin
            sequence = 16'hE79E;
            for (count = 0; count < bits; count = count + 1)
                swd_cycle(1'b1, sequence[count], sampled_value);
        end
    endtask

    task expect_dpidr_index;
        input [255:0] label;
        input integer sweep_index;
        begin
            swd_dp_read(2'd0, read_value, ack);
            if (ack !== ACK_OK || read_value !== EXPECTED_DPIDR) begin
                $display("FAIL: %0s index=%0d ACK=%b DPIDR=%08h",
                         label, sweep_index, ack, read_value);
                $display(
                    "STATE phase=%0d check=%b count=%0d ignore=%b shift=%02h",
                    dut.swd_phase_q, dut.swd_switch_check_q,
                    dut.swd_switch_count_q, dut.swd_switch_ignore_q,
                    dut.swd_shift_q);
                failures = failures + 1;
            end
        end
    endtask

    task abort_request_after_four_bits;
        begin
            // Request for DPIDR, abandoned after four transmitted bits.
            swd_cycle(1'b1, 1'b1, sampled_value);
            swd_cycle(1'b1, 1'b0, sampled_value);
            swd_cycle(1'b1, 1'b1, sampled_value);
            swd_cycle(1'b1, 1'b0, sampled_value);
        end
    endtask

    task dp_write_no_trailing_idle;
        input [1:0] address;
        input [31:0] value;
        output [2:0] transfer_ack;
        integer bit_index;
        reg [7:0] request;
        begin
            request[0] = 1'b1;
            request[1] = 1'b0;
            request[2] = 1'b0;
            request[3] = address[0];
            request[4] = address[1];
            request[5] = ^{address[0], address[1]};
            request[6] = 1'b0;
            request[7] = 1'b1;

            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1)
                swd_cycle(1'b1, request[bit_index], sampled_value);

            swd_cycle(1'b0, 1'b0, sampled_value);
            for (bit_index = 0; bit_index < 3; bit_index = bit_index + 1) begin
                swd_cycle(1'b0, 1'b0, sampled_value);
                transfer_ack[bit_index] = sampled_value;
            end

            if (transfer_ack == 3'b001) begin
                // J-Link uses the standard write turnaround, then can issue
                // the next request without a trailing low idle period.
                swd_cycle(1'b0, 1'b0, sampled_value);
                for (bit_index = 0; bit_index < 32;
                     bit_index = bit_index + 1)
                    swd_cycle(1'b1, value[bit_index], sampled_value);
                swd_cycle(1'b1, ^value, sampled_value);
            end else begin
                swd_cycle(1'b0, 1'b0, sampled_value);
                swd_idle(2);
            end
        end
    endtask

    task dp_read_no_trailing_idle;
        input ap_access;
        input [1:0] address;
        output [31:0] value;
        output [2:0] transfer_ack;
        integer bit_index;
        reg [7:0] request;
        reg [31:0] shifted_data;
        reg received_parity;
        begin
            request[0] = 1'b1;
            request[1] = ap_access;
            request[2] = 1'b1;
            request[3] = address[0];
            request[4] = address[1];
            request[5] = ^{ap_access, 1'b1, address[0], address[1]};
            request[6] = 1'b0;
            request[7] = 1'b1;

            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1)
                swd_cycle(1'b1, request[bit_index], sampled_value);

            swd_cycle(1'b0, 1'b0, sampled_value);
            for (bit_index = 0; bit_index < 3; bit_index = bit_index + 1) begin
                swd_cycle(1'b0, 1'b0, sampled_value);
                transfer_ack[bit_index] = sampled_value;
            end

            value = 32'b0;
            if (transfer_ack == 3'b001) begin
                shifted_data = 32'b0;
                for (bit_index = 0; bit_index < 32;
                     bit_index = bit_index + 1) begin
                    swd_cycle(1'b0, 1'b0, sampled_value);
                    shifted_data[bit_index] = sampled_value;
                end
                swd_cycle(1'b0, 1'b0, received_parity);
                value = shifted_data;
                if (^{shifted_data, received_parity}) begin
                    $display("FAIL: J-Link read data parity");
                    failures = failures + 1;
                end
                // One target-to-host turnaround, with no trailing idle.
                swd_cycle(1'b0, 1'b0, sampled_value);
            end else begin
                swd_cycle(1'b0, 1'b0, sampled_value);
                swd_idle(2);
            end
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        swclk = 1'b0;
        swdio_oe = 1'b0;
        swdio_drive = 1'b0;
        failures = 0;

        repeat (5) @(negedge clk);
        reset_n = 1'b1;
        repeat (3) @(negedge clk);

        // CMSIS-DAP startup: line reset, switch, second reset, then request.
        swd_line_reset_no_delimiter;
        swd_jtag_to_swd;
        swd_line_reset;
        expect_dpidr("initial CMSIS-DAP startup");

        // J-Link's startup includes a switch-sequence scan, two reset-like
        // runs, a short SWDIO pulse train, and a long low idle period. None of
        // the intermediate pulse train is a transfer request.
        jlink_startup_prefix;
        expect_dpidr("J-Link captured startup");

        // J-Link chains a write after a DP read turnaround, then further
        // writes directly after write parity bits.
        dp_read_no_trailing_idle(1'b0, 2'd0, read_value, ack);
        check_bit(3'b001, ack, "J-Link DPIDR read ACK before write");
        if (read_value !== EXPECTED_DPIDR) begin
            $display("FAIL: J-Link DPIDR before write=%08h", read_value);
            failures = failures + 1;
        end
        dp_write_no_trailing_idle(2'd0, 32'h0000_001E, ack);
        check_bit(3'b001, ack, "J-Link back-to-back write ACK");
        dp_write_no_trailing_idle(2'd1, 32'h5000_0000, ack);
        check_bit(3'b001, ack, "J-Link back-to-back CTRL/STAT write ACK");
        swd_dp_read(2'd1, read_value, ack);
        check_bit(3'b001, ack, "J-Link CTRL/STAT read ACK");
        if (read_value !== 32'hF000_0000) begin
            $display("FAIL: J-Link CTRL/STAT read value=%08h", read_value);
            failures = failures + 1;
        end

        dp_write_no_trailing_idle(2'd2, 32'h0000_00F0, ack);
        check_bit(3'b001, ack, "J-Link AP bank select write ACK");
        dp_read_no_trailing_idle(1'b0, 2'd2, read_value, ack);
        check_bit(3'b001, ack, "J-Link SELECT read ACK");
        if (read_value !== 32'h0000_00F0) begin
            $display("FAIL: J-Link SELECT read value=%08h", read_value);
            failures = failures + 1;
        end
        dp_read_no_trailing_idle(1'b1, 2'd3, read_value, ack);
        check_bit(3'b001, ack, "J-Link chained AP IDR read ACK");
        if (read_value !== 32'h2477_0011) begin
            $display("FAIL: J-Link chained AP IDR value=%08h", read_value);
            failures = failures + 1;
        end
        swd_dp_write(2'd2, 32'h0000_0000);

        // CMSIS-DAP inserts low idle clocks before a subsequent request.
        swd_line_reset;
        idle_low(19);
        expect_dpidr("reset, idle-low, request");

        check_bit(1'b1, dut.swd_switch_seen_q,
                  "switch sequence is recognized");
        check_bit(1'b0, dut.swd_switch_check_q,
                  "second reset does not re-arm switch detector");
        check_bit(1'b0, dut.swd_switch_ignore_q,
                  "second reset clears switch ignore");
        check_bit(dut.swd_ack_q[0], debug_state[1],
                  "debug_state[1] ACK bit 0");
        check_bit(dut.swd_ack_q[1], debug_state[2],
                  "debug_state[2] ACK bit 1");
        check_bit(dut.swd_ack_q[2], debug_state[3],
                  "debug_state[3] ACK bit 2");
        check_bit(1'b0, debug_state[4],
                  "debug_state[4] reserved");
        check_bit(dut.swd_phase_q[0], debug_state[5],
                  "debug_state[5] phase bit 0");
        check_bit(dut.swd_phase_q[1], debug_state[6],
                  "debug_state[6] phase bit 1");
        check_bit(dut.swd_phase_q[2], debug_state[7],
                  "debug_state[7] phase bit 2");
        check_bit(dut.swd_reset_high_tail_q, debug_state[0],
                  "debug_state[0] reset high tail");

        // Long line resets must also work through the full switch sequence.
        swd_line_reset_cycles(200);
        swd_jtag_to_swd;
        swd_line_reset;
        expect_dpidr("200-cycle reset/switch/reset");

        for (index = 0; index < 32; index = index + 1) begin
            swd_line_reset;
            idle_low(index);
            expect_dpidr_index("idle-low sweep", index);
        end

        // Repeating the switch sequence must not desynchronize the parser.
        swd_line_reset_no_delimiter;
        swd_jtag_to_swd;
        swd_line_reset_no_delimiter;
        swd_jtag_to_swd;
        swd_line_reset;
        expect_dpidr("repeated switch/reset sequence");

        // Invalid traffic followed by a line reset must not poison history.
        swd_line_reset;
        idle_low(3);
        alternating_noise(23);
        idle_high(7);
        swd_line_reset;
        expect_dpidr("request after noise and line reset");

        // An aborted request followed by a line reset must recover cleanly.
        swd_line_reset;
        abort_request_after_four_bits;
        swd_line_reset;
        expect_dpidr("recover from aborted request");

        // Reset in the middle of serial traffic must reinitialize the parser.
        swd_line_reset;
        abort_request_after_four_bits;
        reset_n = 1'b0;
        repeat (5) @(negedge clk);
        reset_n = 1'b1;
        repeat (3) @(negedge clk);
        swd_line_reset_no_delimiter;
        swd_jtag_to_swd;
        swd_line_reset;
        expect_dpidr("recover after synchronous reset");

        // Repeated back-to-back reads exercise history clearing every time.
        swd_line_reset_no_delimiter;
        swd_jtag_to_swd;
        swd_line_reset;
        for (index = 0; index < 12; index = index + 1)
            expect_dpidr("repeated DPIDR read");

        // AP IDR is another fixed read path with independent packed data.
        swd_dp_write(2'd2, 32'h0000_00F0);
        for (index = 0; index < 6; index = index + 1) begin
            swd_transfer(1'b1, 1'b0, 2'd3, 32'b0,
                         1'b0, ack, read_value, sampled_value);
            if (ack !== ACK_OK) begin
                $display("FAIL: repeated AP IDR ACK=%b", ack);
                failures = failures + 1;
            end
            if (read_value !== 32'h2477_0011) begin
                $display("FAIL: repeated AP IDR=%08h", read_value);
                failures = failures + 1;
            end
        end
        swd_dp_write(2'd2, 32'h0000_0000);

        // A parity-invalid packet must be ignored, followed by normal traffic.
        swd_transfer(1'b0, 1'b0, 2'd0, 32'b0, 1'b1,
                     ack, read_value, sampled_value);
        expect_dpidr("recover after request parity error without reset");

        swd_line_reset_no_delimiter;
        swd_jtag_to_swd;
        swd_line_reset;
        expect_dpidr("recover after request parity error");

        if (failures == 0)
            $display("PASS: m3_swd_sync");
        else
            $display("FAIL: m3_swd_sync (%0d failures)", failures);
        $finish;
    end
endmodule
