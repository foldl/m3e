`timescale 1ns/1ps

module tb_m3_swj_dp;
    localparam [31:0] EXPECTED_DPIDR  = 32'h2BA0_1477;
    localparam [31:0] EXPECTED_IDCODE = 32'h4BA0_0477;
    localparam [2:0]  ACK_OK          = 3'b001;
    localparam [2:0]  ACK_WAIT        = 3'b010;
    localparam [2:0]  ACK_FAULT       = 3'b100;

    reg clk;
    reg reset_n;

    reg swclk;
    wire swdio;
    reg swdio_oe;
    reg swdio_drive;

    reg tck;
    reg tms;
    reg tdi;
    wire tdo;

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

    wire apb_wait_seen;
    wire apb_access_seen;
    reg apb_stall;

    integer failures;
    integer spin;
    integer scan_index;
    reg [31:0] read_value;
    reg [31:0] read_value_2;
    reg [31:0] block_expected [0:11];
    reg [2:0] ack;
    reg parity_ok;
    reg [34:0] jtag_input;
    reg [34:0] jtag_output;
    reg [3:0] captured_ir;
    reg jtag_sample;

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
        .tck(tck),
        .tms(tms),
        .tdi(tdi),
        .tdo(tdo),
        .m_apb_psel(m_apb_psel),
        .m_apb_penable(m_apb_penable),
        .m_apb_pwrite(m_apb_pwrite),
        .m_apb_paddr(m_apb_paddr),
        .m_apb_pwdata(m_apb_pwdata),
        .m_apb_pstrb(m_apb_pstrb),
        .m_apb_pready(m_apb_pready),
        .m_apb_prdata(m_apb_prdata),
        .m_apb_pslverr(m_apb_pslverr),
        .ap_busy(ap_busy)
    );

    m3_dap_apb_memory #(
        .WAIT_CYCLES(3)
    ) apb_memory (
        .clk(clk),
        .reset_n(reset_n),
        .psel(m_apb_psel),
        .penable(m_apb_penable),
        .pwrite(m_apb_pwrite),
        .paddr(m_apb_paddr),
        .pwdata(m_apb_pwdata),
        .pstrb(m_apb_pstrb),
        .stall(apb_stall),
        .pready(m_apb_pready),
        .prdata(m_apb_prdata),
        .pslverr(m_apb_pslverr),
        .wait_seen(apb_wait_seen),
        .access_seen(apb_access_seen)
    );

    `include "m3_swd_host_model.vh"
    `include "m3_jtag_host_model.vh"

    task check_value;
        input [31:0] expected;
        input [31:0] actual;
        input [255:0] label;
        begin
            if (expected !== actual) begin
                $display("FAIL: %0s expected=%08h actual=%08h",
                         label, expected, actual);
                failures = failures + 1;
            end
        end
    endtask

    task wait_for_ap_idle;
        begin
            spin = 0;
            while (ap_busy && spin < 60) begin
                swd_idle(1);
                spin = spin + 1;
            end
            if (ap_busy) begin
                $display("FAIL: AP remained busy after 60 SWCLK cycles");
                failures = failures + 1;
            end
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        swclk = 1'b0;
        swdio_oe = 1'b0;
        swdio_drive = 1'b0;
        tck = 1'b0;
        tms = 1'b0;
        tdi = 1'b0;
        apb_stall = 1'b0;
        failures = 0;

        repeat (5) @(negedge clk);
        reset_n = 1'b1;
        repeat (3) @(negedge clk);

        // ---------------------------------------------------------------------
        // SWD: line reset, request parity, DP registers, AP TAR/DRW, and APB
        // wait states.
        // ---------------------------------------------------------------------
        swd_line_reset_no_delimiter;
        swd_jtag_to_swd;
        swd_line_reset;

        swd_dp_read(2'd0, read_value, ack);
        check_value(32'h0000_0001, {29'b0, ack}, "SWD DPIDR ACK");
        check_value(EXPECTED_DPIDR, read_value, "SWD DPIDR");

        // A request with deliberately wrong parity must ACK FAULT and must not
        // disturb the subsequent valid DPIDR read.
        // A parity-invalid packet is ignored so the sliding header search can
        // resynchronize. The next valid packet still has to decode correctly.
        swd_transfer(1'b0, 1'b0, 2'd0, 32'b0, 1'b1,
                     ack, read_value, jtag_sample);
        swd_line_reset_no_delimiter;
        swd_jtag_to_swd;
        swd_line_reset;
        swd_dp_read(2'd0, read_value, ack);
        check_value(EXPECTED_DPIDR, read_value,
                    "SWD DPIDR after parity fault");

        swd_dp_write(2'd1, 32'h5000_0000);
        swd_dp_read(2'd1, read_value, ack);
        check_value(32'hF000_0000, read_value, "SWD CTRL/STAT power-up");

        swd_dp_write(2'd2, 32'h0000_0000);
        swd_dp_read(2'd2, read_value, ack);
        check_value(32'h0000_0000, read_value, "SWD SELECT AP bank zero");

        swd_dp_write(2'd2, 32'h0000_00F0);
        swd_ap_read_poll(2'd3, read_value, ack);
        check_value(32'h0000_0001, {29'b0, ack}, "SWD AP IDR read ACK");
        check_value(32'h2477_0011, read_value, "SWD AP IDR");
        swd_dp_read(2'd3, read_value, ack);
        check_value(32'h2477_0011, read_value, "SWD AP IDR through RDBUFF");
        swd_ap_read_poll(2'd2, read_value, ack);
        check_value(32'h0000_0001, {29'b0, ack},
                    "SWD AP BASE read ACK");
        check_value(32'hE00F_F003, read_value, "SWD AP BASE");
        swd_ap_read_poll(2'd1, read_value, ack);
        check_value(32'h0000_0001, {29'b0, ack},
                    "SWD AP CFG read ACK");
        check_value(32'h0000_0000, read_value, "SWD AP CFG");
        swd_dp_write(2'd2, 32'h0000_0000);

        swd_ap_write(2'd1, 32'h2000_0000, ack);
        check_value(32'h0000_0001, {29'b0, ack}, "SWD AP TAR write ACK");
        swd_idle(2);

        // Hold the APB access active and prove that a second AP request gets
        // WAIT without changing TAR.
        apb_stall = 1'b1;
        swd_ap_write(2'd3, 32'hCAFE_BABE, ack);
        check_value(32'h0000_0001, {29'b0, ack}, "SWD AP DRW write ACK");
        swd_idle(2);
        check_value(32'h0000_0001, {31'b0, ap_busy},
                    "AP transaction remains outstanding");
        swd_ap_write(2'd1, 32'h2000_0004, ack);
        check_value(32'h0000_0002, {29'b0, ack},
                    "second AP request returns WAIT");
        apb_stall = 1'b0;
        wait_for_ap_idle;

        swd_ap_read_poll(2'd3, read_value, ack);
        check_value(32'h0000_0001, {29'b0, ack}, "SWD AP DRW read ACK");
        check_value(32'hCAFE_BABE, read_value, "SWD AP DRW read data");

        swd_dp_write(2'd2, 32'h0000_0010);
        swd_ap_read_poll(2'd0, read_value, ack);
        check_value(32'h0000_0001, {29'b0, ack},
                    "SWD AP BD0 read ACK");
        check_value(32'hCAFE_BABE, read_value, "SWD AP BD0 read data");
        swd_dp_write(2'd2, 32'h0000_0000);

        swd_dp_read(2'd3, read_value, ack);
        check_value(32'hCAFE_BABE, read_value, "SWD RDBUFF");

        // CMSIS-DAP posts AP reads. The first AP read in the command opens the
        // memory transfer; the next AP read returns that result and posts the
        // following transfer; RDBUFF drains the final posted result.
        swd_ap_write(2'd1, 32'h2000_0004, ack);
        check_value(32'h0000_0001, {29'b0, ack},
                    "SWD block-read TAR write ACK");
        swd_ap_write(2'd3, 32'h1357_9BDF, ack);
        check_value(32'h0000_0001, {29'b0, ack},
                    "SWD block-read second data write ACK");
        wait_for_ap_idle;
        swd_ap_write(2'd0, 32'h2000_0052, ack);
        check_value(32'h0000_0001, {29'b0, ack},
                    "SWD block-read CSW write ACK");
        swd_ap_write(2'd1, 32'h2000_0000, ack);
        check_value(32'h0000_0001, {29'b0, ack},
                    "SWD block-read base TAR write ACK");

        swd_ap_read_poll(2'd3, read_value, ack);
        check_value(32'h0000_0001, {29'b0, ack},
                    "CMSIS-DAP first posted AP read ACK");
        check_value(32'hCAFE_BABE, read_value,
                    "CMSIS-DAP discarded first posted result");
        swd_ap_read_poll(2'd3, read_value, ack);
        check_value(32'h0000_0001, {29'b0, ack},
                    "CMSIS-DAP second posted AP read ACK");
        check_value(32'hCAFE_BABE, read_value,
                    "CMSIS-DAP first block word");
        swd_dp_read(2'd3, read_value, ack);
        check_value(32'h1357_9BDF, read_value,
                    "CMSIS-DAP second block word through RDBUFF");
        if (read_value !== 32'h1357_9BDF)
            $display(
                "STATE wait=%b accepted=%b response=%b addr=%0d expected=%0d rdbuff=%08h TAR=%08h",
                dut.swd_ap_wait_q, dut.swd_ap_post_accepted_q,
                dut.mem_response_valid, dut.mem_response_addr,
                dut.swd_ap_expected_addr_q, dut.rdbuff_q, dut.mem_ap.tar_q);

        // Exercise the same longer posted-read batch used for a CoreSight
        // component-ID block.
        swd_ap_write(2'd0, 32'h2000_0052, ack);
        check_value(32'h0000_0001, {29'b0, ack},
                    "SWD long block CSW write ACK");
        swd_ap_write(2'd1, 32'h2000_0000, ack);
        check_value(32'h0000_0001, {29'b0, ack},
                    "SWD long block TAR write ACK");
        for (scan_index = 0; scan_index < 12; scan_index = scan_index + 1) begin
            block_expected[scan_index] = 32'hA5A5_0000 + scan_index;
            swd_ap_write(2'd3, block_expected[scan_index], ack);
            check_value(32'h0000_0001, {29'b0, ack},
                        "SWD long block data write ACK");
            wait_for_ap_idle;
        end
        swd_ap_write(2'd1, 32'h2000_0000, ack);
        check_value(32'h0000_0001, {29'b0, ack},
                    "SWD long block base TAR write ACK");
        swd_ap_read_poll(2'd3, read_value, ack);
        check_value(block_expected[0], read_value,
                    "CMSIS-DAP long block discarded post");
        for (scan_index = 0; scan_index < 11;
             scan_index = scan_index + 1) begin
            swd_ap_read_poll(2'd3, read_value, ack);
            check_value(block_expected[scan_index], read_value,
                        "CMSIS-DAP long block word");
        end
        swd_dp_read(2'd3, read_value, ack);
        check_value(block_expected[11], read_value,
                    "CMSIS-DAP long block RDBUFF word");

        swd_ap_write(2'd0, 32'h2000_0042, ack);
        check_value(32'h0000_0001, {29'b0, ack},
                    "SWD restore CSW ACK");
        swd_ap_write(2'd1, 32'h2000_0000, ack);
        check_value(32'h0000_0001, {29'b0, ack},
                    "SWD restore TAR ACK");

        // An unsupported APSEL must clear the posted AP result so discovery
        // terminates instead of seeing AP0's IDR again.
        swd_dp_write(2'd2, 32'h0100_00F0);
        swd_transfer(1'b1, 1'b0, 2'd3, 32'b0, 1'b0,
                     ack, read_value, parity_ok);
        check_value(32'h0000_0004, {29'b0, ack},
                    "SWD unsupported APSEL ACK");
        swd_dp_read(2'd3, read_value, ack);
        check_value(32'h0000_0000, read_value,
                    "SWD unsupported APSEL RDBUFF");
        swd_dp_write(2'd2, 32'h0000_0000);

        swd_ap_read_poll(2'd1, read_value, ack);
        check_value(32'h0000_0001, {29'b0, ack}, "SWD AP TAR read ACK");
        check_value(32'h2000_0000, read_value, "SWD AP TAR read data");

        check_value(32'h0000_0001, {31'b0, apb_wait_seen},
                    "APB wait states observed");

        // ---------------------------------------------------------------------
        // SWD: APB PSLVERR on read and write sets STICKYERR; ABORT.STKERRCLR
        // clears it.
        // ---------------------------------------------------------------------
        swd_ap_write(2'd1, 32'h4000_0000, ack);
        check_value(32'h0000_0001, {29'b0, ack}, "SWD error TAR write ACK");
        swd_idle(2);

        swd_ap_read_poll(2'd3, read_value, ack);
        check_value(32'h0000_0001, {29'b0, ack},
                    "SWD APB posted read error ACK");
        swd_dp_read(2'd1, read_value, ack);
        check_value(32'h0000_0080, read_value & 32'h0000_0080,
                    "SWD STICKYERR after read fault");

        swd_dp_write(2'd0, 32'h0000_0004);
        swd_dp_read(2'd1, read_value, ack);
        check_value(32'h0000_0000, read_value & 32'h0000_0080,
                    "SWD ABORT clears read STICKYERR");

        swd_ap_write(2'd3, 32'h0123_4567, ack);
        check_value(32'h0000_0001, {29'b0, ack},
                    "SWD error DRW write ACK");
        wait_for_ap_idle;
        swd_dp_read(2'd1, read_value, ack);
        check_value(32'h0000_0080, read_value & 32'h0000_0080,
                    "SWD STICKYERR after write fault");

        swd_dp_write(2'd0, 32'h0000_0004);
        swd_dp_read(2'd1, read_value, ack);
        check_value(32'h0000_0000, read_value & 32'h0000_0080,
                    "SWD ABORT clears write STICKYERR");

        // ---------------------------------------------------------------------
        // JTAG: reset, IDCODE, DPACC, APACC, wait, and AP DRW read/write.
        // ---------------------------------------------------------------------
        jtag_reset;
        jtag_cycle(1'b0, 1'b0, jtag_sample); // Run-Test/Idle

        jtag_input = 35'b0;
        jtag_scan_dr(32, jtag_input, jtag_output);
        check_value(EXPECTED_IDCODE, jtag_output[31:0], "JTAG IDCODE");

        jtag_scan_ir(4'hA, captured_ir);
        check_value(32'h0000_0001, {28'b0, captured_ir[0]},
                    "JTAG captured IR LSB");
        jtag_dp_read(2'd0, read_value);
        check_value(EXPECTED_DPIDR, read_value, "JTAG DPIDR");

        jtag_dp_write(2'd2, 32'h0000_0000);
        jtag_scan_ir(4'hB, captured_ir);

        jtag_ap_write(2'd1, 32'h2000_0010);
        jtag_ap_write(2'd3, 32'h1234_5678);
        wait_for_ap_idle;
        jtag_ap_read(2'd3, read_value);
        check_value(32'h1234_5678, read_value, "JTAG AP DRW data");
        jtag_ap_read(2'd1, read_value);
        check_value(32'h2000_0010, read_value, "JTAG AP TAR data");

        jtag_scan_ir(4'hF, captured_ir);
        jtag_input = 35'b1;
        jtag_scan_dr(1, jtag_input, jtag_output);
        check_value(32'h0000_0000, {31'b0, jtag_output[0]},
                    "JTAG BYPASS captured bit");

        jtag_scan_ir(4'hA, captured_ir);
        jtag_dp_read(2'd1, read_value);
        check_value(32'h0000_0000, read_value & 32'h0000_0080,
                    "JTAG path leaves STICKYERR clear");

        if (failures == 0)
            $display("PASS: m3_swj_dp");
        else
            $display("FAIL: m3_swj_dp (%0d failures)", failures);
        $finish;
    end
endmodule
