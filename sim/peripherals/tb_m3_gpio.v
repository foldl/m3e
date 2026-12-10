`timescale 1ns/1ps

module tb_m3_gpio;
    localparam [31:0] REG_DIR        = 32'h000;
    localparam [31:0] REG_OUT        = 32'h004;
    localparam [31:0] REG_IN         = 32'h008;
    localparam [31:0] REG_SET        = 32'h00C;
    localparam [31:0] REG_CLR        = 32'h010;
    localparam [31:0] REG_TOGGLE     = 32'h014;
    localparam [31:0] REG_INT_ENABLE = 32'h018;
    localparam [31:0] REG_INT_RISE   = 32'h01C;
    localparam [31:0] REG_INT_FALL   = 32'h020;
    localparam [31:0] REG_INT_STATUS = 32'h024;

    reg clk = 1'b0;
    reg reset_n = 1'b0;
    always #5 clk = ~clk;

    reg [0:0] awid = 1'b0;
    reg [31:0] awaddr = 32'b0;
    reg [3:0] awlen = 4'b0;
    reg [2:0] awsize = 3'b010;
    reg [1:0] awburst = 2'b01;
    reg [2:0] awprot = 3'b0;
    reg awvalid = 1'b0;
    wire awready;
    reg [31:0] wdata = 32'b0;
    reg [3:0] wstrb = 4'hF;
    reg wlast = 1'b1;
    reg wvalid = 1'b0;
    wire wready;
    wire [0:0] bid;
    wire [1:0] bresp;
    wire bvalid;
    reg bready = 1'b1;

    reg [0:0] arid = 1'b0;
    reg [31:0] araddr = 32'b0;
    reg [3:0] arlen = 4'b0;
    reg [2:0] arsize = 3'b010;
    reg [1:0] arburst = 2'b01;
    reg [2:0] arprot = 3'b0;
    reg arvalid = 1'b0;
    wire arready;
    wire [0:0] rid;
    wire [31:0] rdata;
    wire [1:0] rresp;
    wire rlast;
    wire rvalid;
    reg rready = 1'b1;

    wire [31:0] gpio_pad;
    wire gpio_irq;
    reg external_oe = 1'b1;
    reg [31:0] external_data = 32'hFFFF_FFFF;

    wire [31:0] read_data;
    reg [1:0] read_response;
    reg [31:0] value;
    integer failures = 0;

    assign gpio_pad = external_oe ? external_data : 32'bz;

    genvar pull_index;
    generate
        for (pull_index = 0; pull_index < 32; pull_index = pull_index + 1)
            pullup (gpio_pad[pull_index]);
    endgenerate

    m3_gpio dut (
        .clk(clk),
        .reset_n(reset_n),
        .s_axi_awid(awid),
        .s_axi_awaddr(awaddr),
        .s_axi_awlen(awlen),
        .s_axi_awsize(awsize),
        .s_axi_awburst(awburst),
        .s_axi_awprot(awprot),
        .s_axi_awvalid(awvalid),
        .s_axi_awready(awready),
        .s_axi_wdata(wdata),
        .s_axi_wstrb(wstrb),
        .s_axi_wlast(wlast),
        .s_axi_wvalid(wvalid),
        .s_axi_wready(wready),
        .s_axi_bid(bid),
        .s_axi_bresp(bresp),
        .s_axi_bvalid(bvalid),
        .s_axi_bready(bready),
        .s_axi_arid(arid),
        .s_axi_araddr(araddr),
        .s_axi_arlen(arlen),
        .s_axi_arsize(arsize),
        .s_axi_arburst(arburst),
        .s_axi_arprot(arprot),
        .s_axi_arvalid(arvalid),
        .s_axi_arready(arready),
        .s_axi_rid(rid),
        .s_axi_rdata(rdata),
        .s_axi_rresp(rresp),
        .s_axi_rlast(rlast),
        .s_axi_rvalid(rvalid),
        .s_axi_rready(rready),
        .s_ahb_haddr(32'b0),
        .s_ahb_hsize(3'b0),
        .s_ahb_htrans(2'b0),
        .s_ahb_hwrite(1'b0),
        .s_ahb_hprot(4'b0),
        .s_ahb_hwdata(32'b0),
        .s_ahb_hstrb(4'b0),
        .s_ahb_hready(1'b0),
        .s_ahb_hreadyout(),
        .s_ahb_hresp(),
        .s_ahb_hrdata(),
        .gpio_pad(gpio_pad),
        .gpio_irq(gpio_irq)
    );

    task fail;
        input [8*96-1:0] message;
        begin
            $display("FAIL: %0s", message);
            failures = failures + 1;
        end
    endtask

    task axi_write;
        input [31:0] address;
        input [31:0] data;
        input [3:0] strobes;
        output [1:0] response;
        begin
            @(negedge clk);
            awaddr = address;
            wdata = data;
            wstrb = strobes;
            awvalid = 1'b1;
            wvalid = 1'b1;
            @(posedge clk);
            while (!(awready && wready)) @(posedge clk);
            @(negedge clk);
            awvalid = 1'b0;
            wvalid = 1'b0;
            wait (bvalid);
            response = bresp;
            @(posedge clk);
        end
    endtask

    task axi_read;
        input [31:0] address;
        output [31:0] data;
        output [1:0] response;
        begin
            @(negedge clk);
            araddr = address;
            arvalid = 1'b1;
            @(posedge clk);
            while (!arready) @(posedge clk);
            @(negedge clk);
            arvalid = 1'b0;
            wait (rvalid);
            data = rdata;
            response = rresp;
            @(posedge clk);
        end
    endtask

    task expect_read;
        input [31:0] address;
        input [31:0] expected;
        input [8*64-1:0] label;
        begin
            axi_read(address, value, read_response);
            if (read_response !== 2'b00 || value !== expected) begin
                $display("FAIL: %0s address=%08h expected=%08h actual=%08h resp=%b",
                         label, address, expected, value, read_response);
                failures = failures + 1;
            end
        end
    endtask

    initial begin
        repeat (3) @(posedge clk);
        reset_n = 1'b1;
        repeat (2) @(posedge clk);

        expect_read(REG_DIR, 32'b0, "reset DIR");
        expect_read(REG_OUT, 32'b0, "reset OUT");

        external_oe = 1'b0;
        axi_write(REG_OUT, 32'hA5A5_5A5A, 4'hF, read_response);
        if (read_response !== 2'b00)
            fail("OUT write response was not OKAY");
        axi_write(REG_DIR, 32'hFFFF_FFFF, 4'hF, read_response);
        if (gpio_pad !== 32'hA5A5_5A5A)
            fail("output pads did not follow OUT/DIR");

        axi_write(REG_SET, 32'h0000_00F0, 4'h3, read_response);
        expect_read(REG_OUT, 32'hA5A5_5AFA, "atomic SET with WSTRB");
        axi_write(REG_CLR, 32'hFFFF_FFFF, 4'hC, read_response);
        expect_read(REG_OUT, 32'h0000_5AFA, "atomic CLR high halfword");
        axi_write(REG_TOGGLE, 32'h0000_FFFF, 4'h3, read_response);
        expect_read(REG_OUT, 32'h0000_A505, "atomic TOGGLE low halfword");
        axi_write(REG_OUT, 32'h1234_5678, 4'h5, read_response);
        expect_read(REG_OUT, 32'h0034_A578, "ordinary OUT byte strobes");

        axi_write(REG_DIR, 32'b0, 4'hF, read_response);
        external_oe = 1'b1;
        external_data = 32'h1234_0000;
        repeat (2) @(posedge clk);
        expect_read(REG_IN, 32'h1234_0000, "raw input readback");

        axi_write(REG_INT_ENABLE, 32'h0000_0005, 4'hF, read_response);
        axi_write(REG_INT_RISE, 32'h0000_0005, 4'hF, read_response);
        axi_write(REG_INT_FALL, 32'h0000_0002, 4'hF, read_response);
        @(negedge clk);
        external_data = 32'h1234_0005;
        repeat (2) @(posedge clk);
        expect_read(REG_INT_STATUS, 32'h0000_0005,
                    "rising edge status");
        if (!gpio_irq)
            fail("enabled edge events did not assert gpio_irq");

        axi_write(REG_INT_STATUS, 32'h0000_0004, 4'hF, read_response);
        expect_read(REG_INT_STATUS, 32'h0000_0001,
                    "interrupt W1C");
        axi_write(REG_INT_STATUS, 32'hFFFF_FFFF, 4'hF, read_response);
        axi_write(REG_INT_FALL, 32'h0000_0001, 4'hF, read_response);
        @(negedge clk);
        external_data = 32'h1234_0000;
        repeat (2) @(posedge clk);
        expect_read(REG_INT_STATUS, 32'h0000_0001,
                    "falling edge status");
        if (!gpio_irq)
            fail("enabled falling edge did not assert gpio_irq");

        axi_write(REG_INT_ENABLE, 32'b0, 4'hF, read_response);
        axi_write(REG_INT_STATUS, 32'hFFFF_FFFF, 4'hF, read_response);
        expect_read(REG_INT_STATUS, 32'b0, "interrupt status clear");
        if (gpio_irq)
            fail("disabled interrupt source asserted gpio_irq");

        axi_read(32'h0000_F00, value, read_response);
        if (read_response !== 2'b10)
            fail("unmapped GPIO address did not return SLVERR");

        if (failures == 0)
            $display("PASS: GPIO AXI registers, pads, aliases, and interrupts");
        else
            $display("FAIL: GPIO (%0d failures)", failures);
        $finish;
    end

    initial begin
        repeat (1000) @(posedge clk);
        fail("timeout");
        $finish;
    end
endmodule
