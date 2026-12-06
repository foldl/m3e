`timescale 1ns/1ps

module tb_m3_axi4lite_master;
    reg clk;
    reg reset_n;
    reg cpu_req;
    reg [31:0] cpu_addr;
    reg cpu_we;
    reg [31:0] cpu_wdata;
    reg [3:0] cpu_wstrb;
    wire [31:0] cpu_rdata;
    wire cpu_ready;
    wire cpu_error;
    wire [31:0] awaddr;
    wire [2:0] awprot;
    wire awvalid;
    reg awready;
    wire [31:0] wdata;
    wire [3:0] wstrb;
    wire wvalid;
    reg wready;
    reg [1:0] bresp;
    reg bvalid;
    wire bready;
    wire [31:0] araddr;
    wire [2:0] arprot;
    wire arvalid;
    reg arready;
    reg [31:0] rdata;
    reg [1:0] rresp;
    reg rvalid;
    wire rready;

    integer failures;

    m3_axi4lite_master dut (
        .clk(clk), .reset_n(reset_n),
        .cpu_req(cpu_req), .cpu_addr(cpu_addr), .cpu_we(cpu_we),
        .cpu_wdata(cpu_wdata), .cpu_wstrb(cpu_wstrb),
        .cpu_rdata(cpu_rdata), .cpu_ready(cpu_ready), .cpu_error(cpu_error),
        .m_axi_awaddr(awaddr), .m_axi_awprot(awprot),
        .m_axi_awvalid(awvalid), .m_axi_awready(awready),
        .m_axi_wdata(wdata), .m_axi_wstrb(wstrb),
        .m_axi_wvalid(wvalid), .m_axi_wready(wready),
        .m_axi_bresp(bresp), .m_axi_bvalid(bvalid), .m_axi_bready(bready),
        .m_axi_araddr(araddr), .m_axi_arprot(arprot),
        .m_axi_arvalid(arvalid), .m_axi_arready(arready),
        .m_axi_rdata(rdata), .m_axi_rresp(rresp),
        .m_axi_rvalid(rvalid), .m_axi_rready(rready)
    );

    always #5 clk = ~clk;

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        cpu_req = 1'b0;
        cpu_addr = 32'b0;
        cpu_we = 1'b0;
        cpu_wdata = 32'b0;
        cpu_wstrb = 4'b0;
        awready = 1'b0;
        wready = 1'b0;
        bresp = 2'b00;
        bvalid = 1'b0;
        arready = 1'b0;
        rdata = 32'b0;
        rresp = 2'b00;
        rvalid = 1'b0;
        failures = 0;
        repeat (3) @(negedge clk);
        reset_n = 1'b1;

        // Successful write with AW/W order reversed and withheld responses.
        @(negedge clk);
        cpu_req = 1'b1;
        cpu_addr = 32'h2000_0040;
        cpu_we = 1'b1;
        cpu_wdata = 32'hA5A5_1234;
        cpu_wstrb = 4'b1101;
        @(negedge clk);
        if ((awvalid !== 1'b1) || (wvalid !== 1'b1) ||
            (awaddr != 32'h2000_0040) ||
            (wdata != 32'hA5A5_1234) || (wstrb != 4'b1101)) begin
            $display("FAIL: write request channels");
            failures = failures + 1;
        end
        if (cpu_ready || cpu_error) begin
            $display("FAIL: completion before write response");
            failures = failures + 1;
        end
        wready = 1'b1;
        @(negedge clk);
        wready = 1'b0;
        cpu_wdata = 32'hFFFF_FFFF;
        if ((awvalid !== 1'b1) || (wvalid !== 1'b0) ||
            (bready !== 1'b1)) begin
            $display("FAIL: W/AW independence or BREADY wait state");
            failures = failures + 1;
        end
        awready = 1'b1;
        @(negedge clk);
        awready = 1'b0;
        if ((awvalid !== 1'b0) || (wvalid !== 1'b0) ||
            (bready !== 1'b1) || cpu_ready || cpu_error) begin
            $display("FAIL: write handshakes before BRESP");
            failures = failures + 1;
        end
        repeat (2) @(negedge clk);
        if (bready !== 1'b1 || cpu_ready || cpu_error) begin
            $display("FAIL: write wait state before BRESP");
            failures = failures + 1;
        end
        bvalid = 1'b1;
        bresp = 2'b00;
        @(negedge clk);
        if ((cpu_ready !== 1'b1) || (cpu_error !== 1'b0)) begin
            $display("FAIL: OKAY BRESP ready=%b err=%b",
                     cpu_ready, cpu_error);
            failures = failures + 1;
        end
        bvalid = 1'b0;
        cpu_req = 1'b0;
        @(negedge clk);

        // Non-OKAY BRESP with AW accepted first and BRESP delayed.
        cpu_req = 1'b1;
        cpu_addr = 32'h2000_0050;
        cpu_we = 1'b1;
        cpu_wdata = 32'h1111_2222;
        cpu_wstrb = 4'b1111;
        @(negedge clk);
        awready = 1'b1;
        @(negedge clk);
        awready = 1'b0;
        if ((awvalid !== 1'b0) || (wvalid !== 1'b1) ||
            (bready !== 1'b1)) begin
            $display("FAIL: write error AW handshake");
            failures = failures + 1;
        end
        wready = 1'b1;
        @(negedge clk);
        wready = 1'b0;
        if ((wvalid !== 1'b0) || (bready !== 1'b1) ||
            cpu_ready || cpu_error) begin
            $display("FAIL: write error W handshake");
            failures = failures + 1;
        end
        repeat (2) @(negedge clk);
        if ((bready !== 1'b1) || cpu_ready || cpu_error) begin
            $display("FAIL: write error wait state before BRESP");
            failures = failures + 1;
        end
        bvalid = 1'b1;
        bresp = 2'b10;
        @(negedge clk);
        if ((cpu_ready !== 1'b0) || (cpu_error !== 1'b1)) begin
            $display("FAIL: non-OKAY BRESP ready=%b err=%b",
                     cpu_ready, cpu_error);
            failures = failures + 1;
        end
        bvalid = 1'b0;
        cpu_req = 1'b0;
        @(negedge clk);
        if (cpu_ready || cpu_error) begin
            $display("FAIL: write error completion was not one cycle");
            failures = failures + 1;
        end

        // Successful read with AR and R wait states.
        cpu_req = 1'b1;
        cpu_addr = 32'h2000_0080;
        cpu_we = 1'b0;
        cpu_wstrb = 4'b0;
        @(negedge clk);
        if ((arvalid !== 1'b1) || (araddr != 32'h2000_0080) ||
            (rready !== 1'b1)) begin
            $display("FAIL: read address channel");
            failures = failures + 1;
        end
        repeat (2) @(negedge clk);
        if ((arvalid !== 1'b1) || (rready !== 1'b1) ||
            cpu_ready || cpu_error) begin
            $display("FAIL: read wait state before AR handshake");
            failures = failures + 1;
        end
        arready = 1'b1;
        @(negedge clk);
        // ARVALID must drop after the address handshake even while ARREADY
        // remains high and the read response is still outstanding.
        if ((arvalid !== 1'b0) || (rready !== 1'b1) ||
            cpu_ready || cpu_error) begin
            $display("FAIL: ARVALID remained high after handshake");
            failures = failures + 1;
        end
        @(negedge clk);
        arready = 1'b0;
        if ((arvalid !== 1'b0) || (rready !== 1'b1) ||
            cpu_ready || cpu_error) begin
            $display("FAIL: read wait state before RRESP");
            failures = failures + 1;
        end
        repeat (2) @(negedge clk);
        if (rready !== 1'b1 || cpu_ready || cpu_error) begin
            $display("FAIL: delayed read response");
            failures = failures + 1;
        end
        rdata = 32'hCAFE_0001;
        rresp = 2'b00;
        rvalid = 1'b1;
        @(negedge clk);
        if ((cpu_ready !== 1'b1) || (cpu_error !== 1'b0) ||
            (cpu_rdata != 32'hCAFE_0001)) begin
            $display("FAIL: OKAY RRESP ready=%b err=%b data=%08h",
                     cpu_ready, cpu_error, cpu_rdata);
            failures = failures + 1;
        end
        rvalid = 1'b0;
        cpu_req = 1'b0;
        @(negedge clk);

        // Non-OKAY RRESP with a delayed response.
        cpu_req = 1'b1;
        cpu_addr = 32'h2000_0090;
        cpu_we = 1'b0;
        @(negedge clk);
        arready = 1'b1;
        @(negedge clk);
        arready = 1'b0;
        if ((arvalid !== 1'b0) || (rready !== 1'b1) ||
            cpu_ready || cpu_error) begin
            $display("FAIL: read error AR handshake");
            failures = failures + 1;
        end
        repeat (2) @(negedge clk);
        if ((rready !== 1'b1) || cpu_ready || cpu_error) begin
            $display("FAIL: read error wait state before RRESP");
            failures = failures + 1;
        end
        rdata = 32'hBAD0_0090;
        rresp = 2'b11;
        rvalid = 1'b1;
        @(negedge clk);
        if ((cpu_ready !== 1'b0) || (cpu_error !== 1'b1) ||
            (cpu_rdata != 32'hBAD0_0090)) begin
            $display("FAIL: non-OKAY RRESP ready=%b err=%b data=%08h",
                     cpu_ready, cpu_error, cpu_rdata);
            failures = failures + 1;
        end
        rvalid = 1'b0;
        cpu_req = 1'b0;
        @(negedge clk);
        if (cpu_ready || cpu_error) begin
            $display("FAIL: read error completion was not one cycle");
            failures = failures + 1;
        end

        if (failures == 0)
            $display("PASS: m3_axi4lite_master");
        else
            $display("FAIL: m3_axi4lite_master (%0d failures)", failures);
        $finish;
    end
endmodule
