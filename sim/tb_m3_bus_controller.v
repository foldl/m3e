`timescale 1ns/1ps

module tb_m3_bus_controller;
    reg         clk;
    reg         reset_n;
    reg         start;
    reg  [31:0] address;
    reg         write_enable;
    reg  [31:0] write_data;
    reg  [1:0]  access_size;
    wire        busy;
    wire        done;
    wire        error;
    wire [31:0] read_data;
    wire        bus_req;
    wire        bus_we;
    wire [31:0] bus_addr;
    wire [31:0] bus_wdata;
    wire [3:0]  bus_wstrb;
    reg  [31:0] bus_rdata;
    reg         bus_ready;
    reg         bus_error;

    integer failures;

    m3_bus_controller dut (
        .clk(clk),
        .reset_n(reset_n),
        .start(start),
        .address(address),
        .write_enable(write_enable),
        .write_data(write_data),
        .access_size(access_size),
        .busy(busy),
        .done(done),
        .error(error),
        .read_data(read_data),
        .bus_req(bus_req),
        .bus_we(bus_we),
        .bus_addr(bus_addr),
        .bus_wdata(bus_wdata),
        .bus_wstrb(bus_wstrb),
        .bus_rdata(bus_rdata),
        .bus_ready(bus_ready),
        .bus_error(bus_error)
    );

    always #5 clk = ~clk;

    task issue_request;
        input [31:0] request_address;
        input        request_write;
        input [31:0] request_data;
        input [1:0]  request_size;
        begin
            @(negedge clk);
            start = 1'b1;
            address = request_address;
            write_enable = request_write;
            write_data = request_data;
            access_size = request_size;
            @(negedge clk);
            start = 1'b0;
            #1;
        end
    endtask

    task complete_request;
        input [31:0] response_data;
        begin
            bus_rdata = response_data;
            bus_ready = 1'b1;
            @(negedge clk);
            bus_ready = 1'b0;
            #1;
        end
    endtask

    task expect_request;
        input        expected_req;
        input        expected_we;
        input [31:0] expected_address;
        input [31:0] expected_data;
        input [3:0]  expected_strobes;
        input [255:0] label;
        begin
            if ((bus_req !== expected_req) || (bus_we !== expected_we) ||
                (bus_addr !== expected_address) ||
                (bus_wdata !== expected_data) ||
                (bus_wstrb !== expected_strobes)) begin
                $display("FAIL: %0s req=%b we=%b addr=%08h data=%08h strb=%b",
                         label, bus_req, bus_we, bus_addr, bus_wdata,
                         bus_wstrb);
                failures = failures + 1;
            end
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        start = 1'b0;
        address = 32'b0;
        write_enable = 1'b0;
        write_data = 32'b0;
        access_size = 2'b0;
        bus_rdata = 32'b0;
        bus_ready = 1'b0;
        bus_error = 1'b0;
        failures = 0;

        repeat (2) @(negedge clk);
        reset_n = 1'b1;

        issue_request(32'h1002, 1'b1, 32'h0000_ABCD, 2'd1);
        expect_request(1'b1, 1'b1, 32'h1000, 32'hABCD_0000,
                       4'b1100, "aligned halfword");

        // Change caller inputs while waiting: the transaction must remain stable.
        address = 32'hDEAD_BEEF;
        write_data = 32'h1234_5678;
        @(negedge clk);
        @(negedge clk);
        expect_request(1'b1, 1'b1, 32'h1000, 32'hABCD_0000,
                       4'b1100, "stable request");
        complete_request(32'hCAFE_BABE);
        if (!done || error || read_data !== 32'hCAFE_BABE) begin
            $display("FAIL: transaction completion done=%b error=%b data=%08h",
                     done, error, read_data);
            failures = failures + 1;
        end

        issue_request(32'h2001, 1'b1, 32'h0000_00FE, 2'd0);
        expect_request(1'b1, 1'b1, 32'h2000, 32'h0000_FE00,
                       4'b0010, "byte lane");
        complete_request(32'h0);

        // A halfword at offset one fits in one word but still needs lane 1.
        issue_request(32'h2101, 1'b1, 32'h0000_BEEF, 2'd1);
        expect_request(1'b1, 1'b1, 32'h2100, 32'h00BE_EF00,
                       4'b0110, "unaligned halfword within word");
        complete_request(32'h0);

        // A halfword at offset three crosses into the next aligned word.
        issue_request(32'h2203, 1'b1, 32'h0000_ABCD, 2'd1);
        expect_request(1'b1, 1'b1, 32'h2200, 32'hCD00_0000,
                       4'b1000, "crossing halfword first");
        complete_request(32'h0);
        if (done) begin
            $display("FAIL: crossing halfword completed after first word");
            failures = failures + 1;
        end
        expect_request(1'b1, 1'b1, 32'h2204, 32'h0000_00AB,
                       4'b0001, "crossing halfword second");
        complete_request(32'h0);
        if (!done || error) begin
            $display("FAIL: crossing halfword completion done=%b error=%b",
                     done, error);
            failures = failures + 1;
        end

        // Word stores at offsets one, two, and three split at the boundary.
        issue_request(32'h2301, 1'b1, 32'h1122_3344, 2'd2);
        expect_request(1'b1, 1'b1, 32'h2300, 32'h2233_4400,
                       4'b1110, "offset-one word first");
        complete_request(32'h0);
        expect_request(1'b1, 1'b1, 32'h2304, 32'h0000_0011,
                       4'b0001, "offset-one word second");
        complete_request(32'h0);

        issue_request(32'h2402, 1'b1, 32'h1122_3344, 2'd2);
        expect_request(1'b1, 1'b1, 32'h2400, 32'h3344_0000,
                       4'b1100, "offset-two word first");
        complete_request(32'h0);
        expect_request(1'b1, 1'b1, 32'h2404, 32'h0000_1122,
                       4'b0011, "offset-two word second");
        complete_request(32'h0);

        issue_request(32'h2503, 1'b1, 32'h1122_3344, 2'd2);
        expect_request(1'b1, 1'b1, 32'h2500, 32'h4400_0000,
                       4'b1000, "offset-three word first");
        complete_request(32'h0);
        expect_request(1'b1, 1'b1, 32'h2504, 32'h0011_2233,
                       4'b0111, "offset-three word second");
        complete_request(32'h0);

        // Crossing loads assemble the requested bytes into the low lanes.
        issue_request(32'h2603, 1'b0, 32'h0, 2'd1);
        expect_request(1'b1, 1'b0, 32'h2600, 32'h0,
                       4'b0000, "crossing halfword load first");
        complete_request(32'h4433_2211);
        expect_request(1'b1, 1'b0, 32'h2604, 32'h0,
                       4'b0000, "crossing halfword load second");
        complete_request(32'h8877_6655);
        if (!done || error || read_data !== 32'h7766_5544) begin
            $display("FAIL: crossing halfword load done=%b error=%b data=%08h",
                     done, error, read_data);
            failures = failures + 1;
        end

        issue_request(32'h2701, 1'b0, 32'h0, 2'd2);
        expect_request(1'b1, 1'b0, 32'h2700, 32'h0,
                       4'b0000, "crossing word load first");
        complete_request(32'h4433_2211);
        expect_request(1'b1, 1'b0, 32'h2704, 32'h0,
                       4'b0000, "crossing word load second");
        complete_request(32'h8877_6655);
        if (!done || error || read_data !== 32'h5544_3322) begin
            $display("FAIL: crossing word load done=%b error=%b data=%08h",
                     done, error, read_data);
            failures = failures + 1;
        end

        // An error in either phase aborts the whole core-level transaction.
        issue_request(32'h2802, 1'b0, 32'h0, 2'd2);
        complete_request(32'h4433_2211);
        bus_error = 1'b1;
        @(negedge clk);
        bus_error = 1'b0;
        if (!error || done) begin
            $display("FAIL: bus error done=%b error=%b", done, error);
            failures = failures + 1;
        end

        if (failures == 0)
            $display("PASS: m3_bus_controller");
        else
            $display("FAIL: m3_bus_controller (%0d failures)", failures);
        $finish;
    end
endmodule

