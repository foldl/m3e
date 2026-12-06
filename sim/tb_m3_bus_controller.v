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

        @(negedge clk);
        start = 1'b1;
        address = 32'h1002;
        write_enable = 1'b1;
        write_data = 32'hABCD;
        access_size = 2'd1;
        @(negedge clk);
        start = 1'b0;
        if (!bus_req || bus_wstrb !== 4'b1100 ||
            bus_wdata !== 32'hABCD_0000 || bus_addr !== 32'h1000) begin
            $display("FAIL: halfword request req=%b strb=%b data=%08h addr=%08h",
                     bus_req, bus_wstrb, bus_wdata, bus_addr);
            failures = failures + 1;
        end

        // Change caller inputs while waiting: the transaction must remain stable.
        address = 32'hDEAD_BEEF;
        write_data = 32'h1234_5678;
        @(negedge clk);
        @(negedge clk);
        if (bus_addr !== 32'h1000 || bus_wdata !== 32'hABCD_0000) begin
            $display("FAIL: transaction attributes changed while waiting");
            failures = failures + 1;
        end
        bus_rdata = 32'hCAFE_BABE;
        bus_ready = 1'b1;
        @(negedge clk);
        bus_ready = 1'b0;
        if (!done || error || read_data !== 32'hCAFE_BABE) begin
            $display("FAIL: transaction completion done=%b error=%b data=%08h",
                     done, error, read_data);
            failures = failures + 1;
        end

        @(negedge clk);
        start = 1'b1;
        address = 32'h2001;
        write_enable = 1'b1;
        write_data = 32'hFE;
        access_size = 2'd0;
        @(negedge clk);
        start = 1'b0;
        if (bus_wstrb !== 4'b0010 || bus_wdata !== 32'h0000_FE00) begin
            $display("FAIL: byte lane strb=%b data=%08h", bus_wstrb, bus_wdata);
            failures = failures + 1;
        end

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

