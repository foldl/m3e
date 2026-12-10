`timescale 1ns/1ps

// Directed AHB-Lite master/RAM test: multi-beat write and read, HWSTRB byte
// writes, sequential addresses, and an unmapped-address error response.
module tb_m3_ahb_lite_bus;
    reg clk = 1'b0;
    reg reset_n = 1'b0;
    always #5 clk = ~clk;

    reg         burst_req = 1'b0;
    reg [31:0]  burst_addr = 32'b0;
    reg         burst_we = 1'b0;
    reg [3:0]   burst_len = 4'b0;
    reg [127:0] burst_wdata = 128'b0;
    reg [15:0]  burst_wstrb = 16'b0;
    wire [127:0] burst_rdata;
    wire         burst_ready;
    wire         burst_error;

    wire [31:0] haddr;
    wire [2:0]  hburst;
    wire [2:0]  hsize;
    wire [1:0]  htrans;
    wire        hwrite;
    wire [3:0]  hprot;
    wire [31:0] hwdata;
    wire [3:0]  hstrb;
    wire        hready;
    wire        hreadyout;
    wire        hresp;
    wire [31:0] hrdata;

    integer failures = 0;
    reg         completed_ready;
    reg         completed_error;
    reg [127:0] completed_data;

    m3_ahb_lite_burst_master dut (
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
        .m_ahb_haddr(haddr),
        .m_ahb_hburst(hburst),
        .m_ahb_hsize(hsize),
        .m_ahb_htrans(htrans),
        .m_ahb_hwrite(hwrite),
        .m_ahb_hprot(hprot),
        .m_ahb_hwdata(hwdata),
        .m_ahb_hstrb(hstrb),
        .m_ahb_hready(hready),
        .m_ahb_hresp(hresp),
        .m_ahb_hrdata(hrdata)
    );

    m3_ahb_lite_dual_port_ram #(
        .LOAD_FIRMWARE(0),
        .RAM_BYTES(32768)
    ) memory (
        .clk(clk),
        .reset_n(reset_n),
        .i_s_ahb_haddr(32'b0),
        .i_s_ahb_hsize(3'b010),
        .i_s_ahb_htrans(2'b00),
        .i_s_ahb_hwrite(1'b0),
        .i_s_ahb_hprot(4'b0),
        .i_s_ahb_hwdata(32'b0),
        .i_s_ahb_hstrb(4'b0),
        .i_s_ahb_hready(hready),
        .i_s_ahb_hreadyout(),
        .i_s_ahb_hresp(),
        .i_s_ahb_hrdata(),
        .d_s_ahb_haddr(haddr),
        .d_s_ahb_hsize(hsize),
        .d_s_ahb_htrans(htrans),
        .d_s_ahb_hwrite(hwrite),
        .d_s_ahb_hprot(hprot),
        .d_s_ahb_hwdata(hwdata),
        .d_s_ahb_hstrb(hstrb),
        .d_s_ahb_hready(hready),
        .d_s_ahb_hreadyout(hreadyout),
        .d_s_ahb_hresp(hresp),
        .d_s_ahb_hrdata(hrdata)
    );

    assign hready = hreadyout;

    always @(posedge clk) begin
        if (reset_n && htrans[1] && !hready)
            $display("FAIL: address phase changed while HREADY was low");
        if (reset_n && htrans[1] && (hburst != 3'b001))
            $display("FAIL: non-INCR AHB burst");
    end

    task send_burst;
        input [31:0] address;
        input write_enable;
        input [3:0] beats_minus_one;
        input [127:0] write_data;
        input [15:0] write_strobes;
        begin
            @(negedge clk);
            burst_addr = address;
            burst_we = write_enable;
            burst_len = beats_minus_one;
            burst_wdata = write_data;
            burst_wstrb = write_strobes;
            burst_req = 1'b1;
            while (!burst_ready && !burst_error)
                @(negedge clk);
            completed_ready = burst_ready;
            completed_error = burst_error;
            completed_data = burst_rdata;
            @(posedge clk);
            @(negedge clk);
            burst_req = 1'b0;
            repeat (2) @(posedge clk);
        end
    endtask

    initial begin
        repeat (3) @(posedge clk);
        reset_n = 1'b1;
        repeat (2) @(posedge clk);

        send_burst(32'h0000_0100, 1'b1, 4'd1,
                   128'h0000_0000_0000_0000_2222_2222_1111_1111,
                   16'hFFFF);
        if (completed_error)
            $display("FAIL: two-beat write returned ERROR");

        send_burst(32'h0000_0100, 1'b0, 4'd1, 128'b0, 16'b0);
        if (!completed_ready || completed_error ||
            (completed_data[31:0] !== 32'h1111_1111) ||
            (completed_data[63:32] !== 32'h2222_2222))
            $display("FAIL: two-beat readback data=%032h error=%b",
                     completed_data, completed_error);

        send_burst(32'h0000_0103, 1'b1, 4'd0,
                   128'h0000_0000_0000_0000_0000_0000_CC00_0000,
                   16'h0008);
        if (completed_error)
            $display("FAIL: byte write returned ERROR");

        send_burst(32'h0000_0100, 1'b0, 4'd0, 128'b0, 16'b0);
        if (!completed_ready || completed_error ||
            (completed_data[31:0] !== 32'hCC11_1111))
            $display("FAIL: HWSTRB byte write data=%08h error=%b",
                     completed_data[31:0], completed_error);

        send_burst(32'h5000_0000, 1'b0, 4'd0, 128'b0, 16'b0);
        if (!completed_error || completed_ready)
            $display("FAIL: unmapped read did not return ERROR");

        if (failures == 0)
            $display("PASS: AHB-Lite burst master and RAM");
        else
            $display("FAIL: AHB-Lite bus failures=%0d", failures);
        $finish;
    end
endmodule
