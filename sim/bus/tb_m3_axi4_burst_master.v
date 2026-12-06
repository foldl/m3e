`timescale 1ns/1ps

module tb_m3_axi4_burst_master;
    reg clk;
    reg reset_n;

    reg         burst_req;
    reg [31:0]  burst_addr;
    reg         burst_we;
    reg [3:0]   burst_len;
    reg [127:0] burst_wdata;
    reg [15:0]  burst_wstrb;
    wire [127:0] burst_rdata;
    wire         burst_ready;
    wire         burst_error;

    wire [0:0]  awid;
    wire [31:0] awaddr;
    wire [3:0]  awlen;
    wire [2:0]  awsize;
    wire [1:0]  awburst;
    wire [2:0]  awprot;
    wire        awvalid;
    wire        awready;
    wire [31:0] wdata;
    wire [3:0]  wstrb;
    wire        wlast;
    wire        wvalid;
    wire        wready;
    wire [0:0]  bid;
    wire [1:0]  bresp;
    wire        bvalid;
    wire        bready;

    wire [0:0]  arid;
    wire [31:0] araddr;
    wire [3:0]  arlen;
    wire [2:0]  arsize;
    wire [1:0]  arburst;
    wire [2:0]  arprot;
    wire        arvalid;
    wire        arready;
    wire [0:0]  rid;
    wire [31:0] rdata;
    wire [1:0]  rresp;
    wire        rlast;
    wire        rvalid;
    wire        rready;

    reg [7:0] cfg_aw_wait_cycles;
    reg [7:0] cfg_w_wait_cycles;
    reg [7:0] cfg_b_wait_cycles;
    reg [7:0] cfg_ar_wait_cycles;
    reg [7:0] cfg_r_wait_cycles;
    reg       cfg_write_error;
    reg       cfg_read_error;
    reg [3:0] cfg_read_error_beat;

    integer failures;
    reg        monitor_write;
    reg        monitor_read;
    reg [31:0] expected_addr;
    reg [3:0]  expected_len;
    reg [31:0] expected_wdata [0:15];
    reg [3:0]  expected_wstrb [0:15];
    integer    aw_seen;
    integer    w_seen;
    integer    ar_seen;
    integer    r_seen;
    integer    ready_pulses;
    integer    error_pulses;
    reg        observed_w_before_aw;
    reg        observed_aw_before_w;

    reg        previous_aw_stall;
    reg        previous_w_stall;
    reg        previous_ar_stall;
    reg        previous_r_stall;
    reg [31:0] previous_awaddr;
    reg [3:0]  previous_awlen;
    reg [2:0]  previous_awsize;
    reg [1:0]  previous_awburst;
    reg [31:0] previous_wdata;
    reg [3:0]  previous_wstrb;
    reg        previous_wlast;
    reg [31:0] previous_araddr;
    reg [3:0]  previous_arlen;
    reg [2:0]  previous_arsize;
    reg [1:0]  previous_arburst;
    reg [31:0] previous_rdata;
    reg [1:0]  previous_rresp;
    reg        previous_rlast;

    m3_axi4_burst_master dut (
        .clk(clk),
        .reset_n(reset_n),
        .burst_req(burst_req),
        .burst_addr(burst_addr),
        .burst_we(burst_we),
        .burst_len(burst_len),
        .burst_wdata(burst_wdata),
        .burst_wstrb(burst_wstrb),
        .burst_rdata(burst_rdata),
        .burst_ready(burst_ready),
        .burst_error(burst_error),
        .m_axi_awid(awid),
        .m_axi_awaddr(awaddr),
        .m_axi_awlen(awlen),
        .m_axi_awsize(awsize),
        .m_axi_awburst(awburst),
        .m_axi_awprot(awprot),
        .m_axi_awvalid(awvalid),
        .m_axi_awready(awready),
        .m_axi_wdata(wdata),
        .m_axi_wstrb(wstrb),
        .m_axi_wlast(wlast),
        .m_axi_wvalid(wvalid),
        .m_axi_wready(wready),
        .m_axi_bid(bid),
        .m_axi_bresp(bresp),
        .m_axi_bvalid(bvalid),
        .m_axi_bready(bready),
        .m_axi_arid(arid),
        .m_axi_araddr(araddr),
        .m_axi_arlen(arlen),
        .m_axi_arsize(arsize),
        .m_axi_arburst(arburst),
        .m_axi_arprot(arprot),
        .m_axi_arvalid(arvalid),
        .m_axi_arready(arready),
        .m_axi_rid(rid),
        .m_axi_rdata(rdata),
        .m_axi_rresp(rresp),
        .m_axi_rlast(rlast),
        .m_axi_rvalid(rvalid),
        .m_axi_rready(rready)
    );

    m3_axi4_burst_memory_model mem (
        .clk(clk),
        .reset_n(reset_n),
        .cfg_aw_wait_cycles(cfg_aw_wait_cycles),
        .cfg_w_wait_cycles(cfg_w_wait_cycles),
        .cfg_b_wait_cycles(cfg_b_wait_cycles),
        .cfg_ar_wait_cycles(cfg_ar_wait_cycles),
        .cfg_r_wait_cycles(cfg_r_wait_cycles),
        .cfg_write_error(cfg_write_error),
        .cfg_read_error(cfg_read_error),
        .cfg_read_error_beat(cfg_read_error_beat),
        .s_awid(awid),
        .s_awaddr(awaddr),
        .s_awlen(awlen),
        .s_awsize(awsize),
        .s_awburst(awburst),
        .s_awprot(awprot),
        .s_awvalid(awvalid),
        .s_awready(awready),
        .s_wdata(wdata),
        .s_wstrb(wstrb),
        .s_wlast(wlast),
        .s_wvalid(wvalid),
        .s_wready(wready),
        .s_bid(bid),
        .s_bresp(bresp),
        .s_bvalid(bvalid),
        .s_bready(bready),
        .s_arid(arid),
        .s_araddr(araddr),
        .s_arlen(arlen),
        .s_arsize(arsize),
        .s_arburst(arburst),
        .s_arprot(arprot),
        .s_arvalid(arvalid),
        .s_arready(arready),
        .s_rid(rid),
        .s_rdata(rdata),
        .s_rresp(rresp),
        .s_rlast(rlast),
        .s_rvalid(rvalid),
        .s_rready(rready)
    );

    always #5 clk = ~clk;

    task clear_transaction_monitor;
        integer i;
        begin
            monitor_write = 1'b0;
            monitor_read = 1'b0;
            expected_addr = 32'b0;
            expected_len = 4'b0;
            for (i = 0; i < 16; i = i + 1) begin
                expected_wdata[i] = 32'b0;
                expected_wstrb[i] = 4'b0;
            end
            aw_seen = 0;
            w_seen = 0;
            ar_seen = 0;
            r_seen = 0;
            ready_pulses = 0;
            error_pulses = 0;
            observed_w_before_aw = 1'b0;
            observed_aw_before_w = 1'b0;
        end
    endtask

    task prepare_write_expectation;
        input [31:0] address;
        input [3:0] length;
        input [127:0] write_data;
        input [15:0] write_strb;
        integer i;
        begin
            expected_addr = address;
            expected_len = length;
            for (i = 0; i < 16; i = i + 1) begin
                expected_wdata[i] = write_data >> (i * 32);
                expected_wstrb[i] = write_strb >> (i * 4);
            end
            monitor_write = 1'b1;
        end
    endtask

    task prepare_read_expectation;
        input [31:0] address;
        input [3:0] length;
        begin
            expected_addr = address;
            expected_len = length;
            monitor_read = 1'b1;
        end
    endtask

    task issue_burst;
        input        write_enable;
        input [31:0] address;
        input [3:0]  length;
        input [127:0] write_data;
        input [15:0] write_strb;
        begin
            @(negedge clk);
            burst_req = 1'b1;
            burst_we = write_enable;
            burst_addr = address;
            burst_len = length;
            burst_wdata = write_data;
            burst_wstrb = write_strb;
        end
    endtask

    task wait_for_completion;
        integer timeout;
        begin
            timeout = 0;
            while (!burst_ready && !burst_error && (timeout < 500)) begin
                @(negedge clk);
                timeout = timeout + 1;
            end
            if (timeout >= 500) begin
                $display("FAIL: burst completion timeout");
                failures = failures + 1;
            end
        end
    endtask

    task hold_request_after_completion;
        begin
            repeat (2) @(negedge clk);
            burst_req = 1'b0;
            burst_addr = 32'b0;
            burst_wdata = 128'b0;
            burst_wstrb = 16'b0;
            burst_len = 4'b0;
        end
    endtask

    task check_no_duplicate_transaction;
        input integer expected_aw_count;
        input integer expected_w_count;
        input integer expected_ar_count;
        input integer expected_r_count;
        begin
            if ((aw_seen != expected_aw_count) ||
                (w_seen != expected_w_count) ||
                (ar_seen != expected_ar_count) ||
                (r_seen != expected_r_count)) begin
                $display(
                    "FAIL: duplicate or missing channel activity aw=%0d/%0d w=%0d/%0d ar=%0d/%0d r=%0d/%0d",
                    aw_seen, expected_aw_count,
                    w_seen, expected_w_count,
                    ar_seen, expected_ar_count,
                    r_seen, expected_r_count);
                failures = failures + 1;
            end
            if ((ready_pulses != 1) || (error_pulses != 0)) begin
                $display("FAIL: expected one ready pulse, got ready=%0d error=%0d",
                         ready_pulses, error_pulses);
                failures = failures + 1;
            end
        end
    endtask

    task check_error_transaction;
        input integer expected_aw_count;
        input integer expected_w_count;
        input integer expected_ar_count;
        input integer expected_r_count;
        begin
            if ((aw_seen != expected_aw_count) ||
                (w_seen != expected_w_count) ||
                (ar_seen != expected_ar_count) ||
                (r_seen != expected_r_count)) begin
                $display(
                    "FAIL: error burst channel counts aw=%0d w=%0d ar=%0d r=%0d",
                    aw_seen, w_seen, ar_seen, r_seen);
                failures = failures + 1;
            end
            if ((ready_pulses != 0) || (error_pulses != 1)) begin
                $display("FAIL: expected one error pulse, got ready=%0d error=%0d",
                         ready_pulses, error_pulses);
                failures = failures + 1;
            end
        end
    endtask

    // Protocol and payload monitors. The causal handshake checks use the
    // master's prior activity counters, while the negedge monitor below checks
    // that VALID payloads remain stable through arbitrary ready delays.
    always @(posedge clk) begin
        if (burst_ready)
            ready_pulses = ready_pulses + 1;
        if (burst_error)
            error_pulses = error_pulses + 1;

        if (awvalid && awready) begin
            if (monitor_write) begin
                if ((awid !== 1'b0) ||
                    (awaddr !== expected_addr) ||
                    (awlen !== expected_len) ||
                    (awsize !== 3'b010) ||
                    (awburst !== 2'b01) ||
                    (awprot !== 3'b000)) begin
                    $display(
                        "FAIL: AW attributes id=%b addr=%08h/%08h len=%0d/%0d size=%0d burst=%0d",
                        awid, awaddr, expected_addr,
                        awlen, expected_len, awsize, awburst);
                    failures = failures + 1;
                end
                if (({20'b0, awaddr[11:0]} +
                     (({28'b0, expected_len} + 32'd1) * 32'd4)) >
                    32'd4096) begin
                    $display("FAIL: AW burst crosses a 4KiB boundary addr=%08h len=%0d",
                             awaddr, expected_len);
                    failures = failures + 1;
                end
                if ((w_seen == 0) && (aw_seen == 0))
                    observed_aw_before_w = 1'b1;
            end
            aw_seen = aw_seen + 1;
        end

        if (wvalid && wready) begin
            if (monitor_write) begin
                if ((wdata !== expected_wdata[w_seen]) ||
                    (wstrb !== expected_wstrb[w_seen]) ||
                    (wlast !== (w_seen == expected_len))) begin
                    $display(
                        "FAIL: W beat %0d data=%08h/%08h strb=%b/%b last=%b/%b",
                        w_seen,
                        wdata, expected_wdata[w_seen],
                        wstrb, expected_wstrb[w_seen],
                        wlast, (w_seen == expected_len));
                    failures = failures + 1;
                end
                if ((aw_seen == 0) && (w_seen == 0))
                    observed_w_before_aw = 1'b1;
            end
            w_seen = w_seen + 1;
        end

        if (arvalid && arready) begin
            if (monitor_read) begin
                if ((arid !== 1'b0) ||
                    (araddr !== expected_addr) ||
                    (arlen !== expected_len) ||
                    (arsize !== 3'b010) ||
                    (arburst !== 2'b01) ||
                    (arprot !== 3'b000)) begin
                    $display(
                        "FAIL: AR attributes id=%b addr=%08h/%08h len=%0d/%0d size=%0d burst=%0d",
                        arid, araddr, expected_addr,
                        arlen, expected_len, arsize, arburst);
                    failures = failures + 1;
                end
                if (({20'b0, araddr[11:0]} +
                     (({28'b0, expected_len} + 32'd1) * 32'd4)) >
                    32'd4096) begin
                    $display("FAIL: AR burst crosses a 4KiB boundary addr=%08h len=%0d",
                             araddr, expected_len);
                    failures = failures + 1;
                end
            end
            ar_seen = ar_seen + 1;
        end

        if (rvalid && rready) begin
            if (monitor_read) begin
                if ((rid !== 1'b0) ||
                    (rlast !== (r_seen == expected_len))) begin
                    $display("FAIL: R beat %0d id=%b last=%b expected=%b",
                             r_seen, rid, rlast,
                             (r_seen == expected_len));
                    failures = failures + 1;
                end
            end
            r_seen = r_seen + 1;
        end
    end

    always @(negedge clk) begin
        if (previous_aw_stall) begin
            if ((awaddr !== previous_awaddr) ||
                (awlen !== previous_awlen) ||
                (awsize !== previous_awsize) ||
                (awburst !== previous_awburst)) begin
                $display("FAIL: AW payload changed while stalled");
                failures = failures + 1;
            end
        end
        previous_aw_stall = awvalid && !awready;
        previous_awaddr = awaddr;
        previous_awlen = awlen;
        previous_awsize = awsize;
        previous_awburst = awburst;

        if (previous_w_stall) begin
            if ((wdata !== previous_wdata) ||
                (wstrb !== previous_wstrb) ||
                (wlast !== previous_wlast)) begin
                $display("FAIL: W payload changed while stalled");
                failures = failures + 1;
            end
        end
        previous_w_stall = wvalid && !wready;
        previous_wdata = wdata;
        previous_wstrb = wstrb;
        previous_wlast = wlast;

        if (previous_ar_stall) begin
            if ((araddr !== previous_araddr) ||
                (arlen !== previous_arlen) ||
                (arsize !== previous_arsize) ||
                (arburst !== previous_arburst)) begin
                $display("FAIL: AR payload changed while stalled");
                failures = failures + 1;
            end
        end
        previous_ar_stall = arvalid && !arready;
        previous_araddr = araddr;
        previous_arlen = arlen;
        previous_arsize = arsize;
        previous_arburst = arburst;

        if (previous_r_stall) begin
            if ((rdata !== previous_rdata) ||
                (rresp !== previous_rresp) ||
                (rlast !== previous_rlast)) begin
                $display("FAIL: R payload changed while stalled");
                failures = failures + 1;
            end
        end
        previous_r_stall = rvalid && !rready;
        previous_rdata = rdata;
        previous_rresp = rresp;
        previous_rlast = rlast;
    end

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        burst_req = 1'b0;
        burst_addr = 32'b0;
        burst_we = 1'b0;
        burst_len = 4'b0;
        burst_wdata = 128'b0;
        burst_wstrb = 16'b0;
        cfg_aw_wait_cycles = 8'b0;
        cfg_w_wait_cycles = 8'b0;
        cfg_b_wait_cycles = 8'b0;
        cfg_ar_wait_cycles = 8'b0;
        cfg_r_wait_cycles = 8'b0;
        cfg_write_error = 1'b0;
        cfg_read_error = 1'b0;
        cfg_read_error_beat = 4'b0;
        failures = 0;
        previous_aw_stall = 1'b0;
        previous_w_stall = 1'b0;
        previous_ar_stall = 1'b0;
        previous_r_stall = 1'b0;
        previous_awaddr = 32'b0;
        previous_awlen = 4'b0;
        previous_awsize = 3'b0;
        previous_awburst = 2'b0;
        previous_wdata = 32'b0;
        previous_wstrb = 4'b0;
        previous_wlast = 1'b0;
        previous_araddr = 32'b0;
        previous_arlen = 4'b0;
        previous_arsize = 3'b0;
        previous_arburst = 2'b0;
        previous_rdata = 32'b0;
        previous_rresp = 2'b0;
        previous_rlast = 1'b0;
        clear_transaction_monitor;

        repeat (3) @(negedge clk);
        reset_n = 1'b1;
        repeat (2) @(negedge clk);

        // Four-beat write. AW is delayed longer than W, so W completes first
        // even though both channels carry the same INCR burst.
        cfg_aw_wait_cycles = 8'd8;
        cfg_w_wait_cycles = 8'd0;
        cfg_b_wait_cycles = 8'd2;
        clear_transaction_monitor;
        prepare_write_expectation(
            32'h0000_0100, 4'd3,
            128'hDDDD_DDDD_CCCC_CCCC_BBBB_BBBB_AAAA_AAAA,
            16'hFFFF);
        issue_burst(
            1'b1, 32'h0000_0100, 4'd3,
            128'hDDDD_DDDD_CCCC_CCCC_BBBB_BBBB_AAAA_AAAA,
            16'hFFFF);
        // The master must use its latched copy after accepting the command.
        @(negedge clk);
        burst_addr = 32'hDEAD_0000;
        burst_len = 4'd0;
        burst_wdata = 128'h1234_5678;
        burst_wstrb = 16'h0001;
        wait_for_completion;
        if (burst_ready !== 1'b1 || burst_error !== 1'b0) begin
            $display("FAIL: four-beat write ready=%b error=%b",
                     burst_ready, burst_error);
            failures = failures + 1;
        end
        if (!observed_w_before_aw) begin
            $display("FAIL: four-beat write did not observe W before AW");
            failures = failures + 1;
        end
        hold_request_after_completion;
        check_no_duplicate_transaction(1, 4, 0, 0);

        // A response error after a complete four-beat W burst must be reported
        // once, drain the AXI write channels, and leave no partial side effect.
        cfg_aw_wait_cycles = 8'd0;
        cfg_w_wait_cycles = 8'd1;
        cfg_b_wait_cycles = 8'd2;
        cfg_write_error = 1'b1;
        clear_transaction_monitor;
        prepare_write_expectation(
            32'h0000_0140, 4'd3,
            128'h4444_4444_3333_3333_2222_2222_1111_1111,
            16'hFFFF);
        issue_burst(
            1'b1, 32'h0000_0140, 4'd3,
            128'h4444_4444_3333_3333_2222_2222_1111_1111,
            16'hFFFF);
        wait_for_completion;
        if (burst_ready !== 1'b0 || burst_error !== 1'b1) begin
            $display("FAIL: four-beat write error ready=%b error=%b",
                     burst_ready, burst_error);
            failures = failures + 1;
        end
        hold_request_after_completion;
        check_error_transaction(1, 4, 0, 0);
        cfg_write_error = 1'b0;

        // One-beat partial write. AW completes first and W is delayed,
        // exercising the opposite independent-channel order.
        cfg_aw_wait_cycles = 8'd0;
        cfg_w_wait_cycles = 8'd4;
        cfg_b_wait_cycles = 8'd0;
        clear_transaction_monitor;
        prepare_write_expectation(
            32'h0000_0110, 4'd0, 128'h0000_0000_1122_3344, 16'h000A);
        issue_burst(
            1'b1, 32'h0000_0110, 4'd0,
            128'h0000_0000_1122_3344, 16'h000A);
        @(negedge clk);
        burst_addr = 32'hBAD0_0000;
        burst_wdata = 128'hFFFF_FFFF_FFFF_FFFF;
        burst_wstrb = 16'hFFFF;
        wait_for_completion;
        if (burst_ready !== 1'b1 || burst_error !== 1'b0) begin
            $display("FAIL: one-beat partial write ready=%b error=%b",
                     burst_ready, burst_error);
            failures = failures + 1;
        end
        if (!observed_aw_before_w) begin
            $display("FAIL: one-beat write did not observe AW before W");
            failures = failures + 1;
        end
        hold_request_after_completion;
        check_no_duplicate_transaction(1, 1, 0, 0);

        // One-beat read verifies byte-strobe side effects and zero extension.
        cfg_ar_wait_cycles = 8'd3;
        cfg_r_wait_cycles = 8'd2;
        clear_transaction_monitor;
        prepare_read_expectation(32'h0000_0110, 4'd0);
        issue_burst(1'b0, 32'h0000_0110, 4'd0, 128'b0, 16'b0);
        wait_for_completion;
        if (burst_ready !== 1'b1 || burst_error !== 1'b0) begin
            $display("FAIL: one-beat read ready=%b error=%b",
                     burst_ready, burst_error);
            failures = failures + 1;
        end
        if (burst_rdata !== 128'h0000_0000_0000_0000_0000_0000_1100_3300) begin
            $display("FAIL: one-beat read data=%032h expected=00000000000000000000000011003300",
                     burst_rdata);
            failures = failures + 1;
        end
        hold_request_after_completion;
        check_no_duplicate_transaction(0, 0, 1, 1);

        // Two- and three-beat reads verify symmetric low-word-first packing.
        clear_transaction_monitor;
        prepare_read_expectation(32'h0000_0100, 4'd1);
        issue_burst(1'b0, 32'h0000_0100, 4'd1, 128'b0, 16'b0);
        wait_for_completion;
        if ((burst_ready !== 1'b1) || (burst_error !== 1'b0) ||
            (burst_rdata !==
             128'h0000_0000_0000_0000_BBBB_BBBB_AAAA_AAAA)) begin
            $display("FAIL: two-beat read ready=%b err=%b data=%032h",
                     burst_ready, burst_error, burst_rdata);
            failures = failures + 1;
        end
        hold_request_after_completion;
        check_no_duplicate_transaction(0, 0, 1, 2);

        clear_transaction_monitor;
        prepare_read_expectation(32'h0000_0100, 4'd2);
        issue_burst(1'b0, 32'h0000_0100, 4'd2, 128'b0, 16'b0);
        wait_for_completion;
        if ((burst_ready !== 1'b1) || (burst_error !== 1'b0) ||
            (burst_rdata !==
             128'h0000_0000_CCCC_CCCC_BBBB_BBBB_AAAA_AAAA)) begin
            $display("FAIL: three-beat read ready=%b err=%b data=%032h",
                     burst_ready, burst_error, burst_rdata);
            failures = failures + 1;
        end
        hold_request_after_completion;
        check_no_duplicate_transaction(0, 0, 1, 3);

        // Four-beat read checks complete packed read data and final RLAST.
        cfg_ar_wait_cycles = 8'd1;
        cfg_r_wait_cycles = 8'd2;
        clear_transaction_monitor;
        prepare_read_expectation(32'h0000_0100, 4'd3);
        issue_burst(1'b0, 32'h0000_0100, 4'd3, 128'b0, 16'b0);
        wait_for_completion;
        if (burst_ready !== 1'b1 || burst_error !== 1'b0) begin
            $display("FAIL: four-beat read ready=%b error=%b",
                     burst_ready, burst_error);
            failures = failures + 1;
        end
        if (burst_rdata !==
            128'hDDDD_DDDD_CCCC_CCCC_BBBB_BBBB_AAAA_AAAA) begin
            $display("FAIL: four-beat read data=%032h", burst_rdata);
            failures = failures + 1;
        end
        hold_request_after_completion;
        check_no_duplicate_transaction(0, 0, 1, 4);

        // A write response error is reported once and suppresses the memory
        // side effect by construction of the model.
        cfg_aw_wait_cycles = 8'd1;
        cfg_w_wait_cycles = 8'd2;
        cfg_b_wait_cycles = 8'd2;
        cfg_write_error = 1'b1;
        clear_transaction_monitor;
        prepare_write_expectation(
            32'h0000_0120, 4'd0, 128'h0000_0000_DEAD_BEEF, 16'h000F);
        issue_burst(
            1'b1, 32'h0000_0120, 4'd0,
            128'h0000_0000_DEAD_BEEF, 16'h000F);
        wait_for_completion;
        if (burst_ready !== 1'b0 || burst_error !== 1'b1) begin
            $display("FAIL: write error ready=%b error=%b",
                     burst_ready, burst_error);
            failures = failures + 1;
        end
        hold_request_after_completion;
        check_error_transaction(1, 1, 0, 0);
        cfg_write_error = 1'b0;

        clear_transaction_monitor;
        prepare_read_expectation(32'h0000_0120, 4'd0);
        issue_burst(1'b0, 32'h0000_0120, 4'd0, 128'b0, 16'b0);
        wait_for_completion;
        if ((burst_ready !== 1'b1) ||
            (burst_rdata[31:0] !== 32'h0000_0000)) begin
            $display("FAIL: error write changed memory ready=%b data=%08h",
                     burst_ready, burst_rdata[31:0]);
            failures = failures + 1;
        end
        hold_request_after_completion;
        check_no_duplicate_transaction(0, 0, 1, 1);

        // Inject an error on beat 2 of a four-beat read. The master must drain
        // through the final beat before reporting one error completion.
        cfg_ar_wait_cycles = 8'd0;
        cfg_r_wait_cycles = 8'd1;
        cfg_read_error = 1'b1;
        cfg_read_error_beat = 4'd2;
        clear_transaction_monitor;
        prepare_read_expectation(32'h0000_0100, 4'd3);
        issue_burst(1'b0, 32'h0000_0100, 4'd3, 128'b0, 16'b0);
        wait_for_completion;
        if (burst_ready !== 1'b0 || burst_error !== 1'b1) begin
            $display("FAIL: mid-burst read error ready=%b error=%b",
                     burst_ready, burst_error);
            failures = failures + 1;
        end
        if (burst_rdata !==
            128'hDDDD_DDDD_CCCC_CCCC_BBBB_BBBB_AAAA_AAAA) begin
            $display("FAIL: mid-burst read data=%032h", burst_rdata);
            failures = failures + 1;
        end
        hold_request_after_completion;
        check_error_transaction(0, 0, 1, 4);
        cfg_read_error = 1'b0;

        // The next read proves the failed burst did not leave the master stuck
        // or consume a queued response from the next transaction.
        clear_transaction_monitor;
        prepare_read_expectation(32'h0000_0110, 4'd0);
        issue_burst(1'b0, 32'h0000_0110, 4'd0, 128'b0, 16'b0);
        wait_for_completion;
        if ((burst_ready !== 1'b1) ||
            (burst_rdata[31:0] !== 32'h1100_3300)) begin
            $display("FAIL: read recovery ready=%b data=%08h",
                     burst_ready, burst_rdata[31:0]);
            failures = failures + 1;
        end
        hold_request_after_completion;
        check_no_duplicate_transaction(0, 0, 1, 1);

        // A command outside the four-beat payload cannot be represented on
        // the CPU-side data bus and must fail without emitting AXI traffic.
        clear_transaction_monitor;
        prepare_write_expectation(
            32'h0000_0130, 4'd4, 128'h0, 16'h0);
        issue_burst(1'b1, 32'h0000_0130, 4'd4, 128'h0, 16'h0);
        wait_for_completion;
        if (burst_ready !== 1'b0 || burst_error !== 1'b1) begin
            $display("FAIL: unsupported length ready=%b error=%b",
                     burst_ready, burst_error);
            failures = failures + 1;
        end
        hold_request_after_completion;
        check_error_transaction(0, 0, 0, 0);

        repeat (2) @(negedge clk);
        if (failures == 0)
            $display("PASS: m3_axi4_burst_master");
        else
            $display("FAIL: m3_axi4_burst_master (%0d failures)", failures);
        $finish;
    end

endmodule
