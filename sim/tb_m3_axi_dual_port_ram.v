`timescale 1ns/1ps

module tb_m3_axi_dual_port_ram;
    wire [31:0] errors_1k;
    wire [31:0] errors_32k;
    wire        done_1k;
    wire        done_32k;

    m3_axi_dual_port_ram_test_harness #(
        .RAM_BYTES(1024)
    ) test_1k (
        .errors(errors_1k),
        .done(done_1k)
    );

    m3_axi_dual_port_ram_test_harness #(
        .RAM_BYTES(32768)
    ) test_32k (
        .errors(errors_32k),
        .done(done_32k)
    );

    initial begin
        wait (done_1k && done_32k);
        if ((errors_1k != 0) || (errors_32k != 0)) begin
            $display("FAIL: parameterized RAM test found %0d error(s)",
                     errors_1k + errors_32k);
            $finish;
        end
        $display("PASS: parameterized RAM geometries and aliases");
        $finish;
    end
endmodule

module m3_axi_dual_port_ram_test_harness #(
    parameter integer RAM_BYTES = 32768,
    parameter FIRMWARE_HEX = "firmware.hex"
) (
    output reg [31:0] errors,
    output reg        done
);
    localparam [31:0] SRAM_BASE = 32'h2000_0000;
    localparam [31:0] LAST_WORD = RAM_BYTES - 4;

    reg clk;
    reg reset_n;

    reg [0:0]  i_s_awid;
    reg [31:0] i_s_awaddr;
    reg [3:0]  i_s_awlen;
    reg [2:0]  i_s_awsize;
    reg [1:0]  i_s_awburst;
    reg [2:0]  i_s_awprot;
    reg        i_s_awvalid;
    wire       i_s_awready;
    reg [31:0] i_s_wdata;
    reg [3:0]  i_s_wstrb;
    reg        i_s_wlast;
    reg        i_s_wvalid;
    wire       i_s_wready;
    wire [0:0] i_s_bid;
    wire [1:0] i_s_bresp;
    wire       i_s_bvalid;
    reg        i_s_bready;
    reg [0:0]  i_s_arid;
    reg [31:0] i_s_araddr;
    reg [3:0]  i_s_arlen;
    reg [2:0]  i_s_arsize;
    reg [1:0]  i_s_arburst;
    reg [2:0]  i_s_arprot;
    reg        i_s_arvalid;
    wire       i_s_arready;
    wire [0:0] i_s_rid;
    wire [31:0] i_s_rdata;
    wire [1:0] i_s_rresp;
    wire       i_s_rlast;
    wire       i_s_rvalid;
    reg        i_s_rready;

    reg [0:0]  d_s_awid;
    reg [31:0] d_s_awaddr;
    reg [3:0]  d_s_awlen;
    reg [2:0]  d_s_awsize;
    reg [1:0]  d_s_awburst;
    reg [2:0]  d_s_awprot;
    reg        d_s_awvalid;
    wire       d_s_awready;
    reg [31:0] d_s_wdata;
    reg [3:0]  d_s_wstrb;
    reg        d_s_wlast;
    reg        d_s_wvalid;
    wire       d_s_wready;
    wire [0:0] d_s_bid;
    wire [1:0] d_s_bresp;
    wire       d_s_bvalid;
    reg        d_s_bready;
    reg [0:0]  d_s_arid;
    reg [31:0] d_s_araddr;
    reg [3:0]  d_s_arlen;
    reg [2:0]  d_s_arsize;
    reg [1:0]  d_s_arburst;
    reg [2:0]  d_s_arprot;
    reg        d_s_arvalid;
    wire       d_s_arready;
    wire [0:0] d_s_rid;
    wire [31:0] d_s_rdata;
    wire [1:0] d_s_rresp;
    wire       d_s_rlast;
    wire       d_s_rvalid;
    reg        d_s_rready;

    reg [31:0] read_data;
    reg [1:0]  read_response;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    m3_axi_dual_port_ram #(
        .FIRMWARE_HEX(FIRMWARE_HEX),
        .RAM_BYTES(RAM_BYTES),
        .LOAD_FIRMWARE(0)
    ) dut (
        .clk(clk),
        .reset_n(reset_n),
        .i_s_awid(i_s_awid),
        .i_s_awaddr(i_s_awaddr),
        .i_s_awlen(i_s_awlen),
        .i_s_awsize(i_s_awsize),
        .i_s_awburst(i_s_awburst),
        .i_s_awprot(i_s_awprot),
        .i_s_awvalid(i_s_awvalid),
        .i_s_awready(i_s_awready),
        .i_s_wdata(i_s_wdata),
        .i_s_wstrb(i_s_wstrb),
        .i_s_wlast(i_s_wlast),
        .i_s_wvalid(i_s_wvalid),
        .i_s_wready(i_s_wready),
        .i_s_bid(i_s_bid),
        .i_s_bresp(i_s_bresp),
        .i_s_bvalid(i_s_bvalid),
        .i_s_bready(i_s_bready),
        .i_s_arid(i_s_arid),
        .i_s_araddr(i_s_araddr),
        .i_s_arlen(i_s_arlen),
        .i_s_arsize(i_s_arsize),
        .i_s_arburst(i_s_arburst),
        .i_s_arprot(i_s_arprot),
        .i_s_arvalid(i_s_arvalid),
        .i_s_arready(i_s_arready),
        .i_s_rid(i_s_rid),
        .i_s_rdata(i_s_rdata),
        .i_s_rresp(i_s_rresp),
        .i_s_rlast(i_s_rlast),
        .i_s_rvalid(i_s_rvalid),
        .i_s_rready(i_s_rready),
        .d_s_awid(d_s_awid),
        .d_s_awaddr(d_s_awaddr),
        .d_s_awlen(d_s_awlen),
        .d_s_awsize(d_s_awsize),
        .d_s_awburst(d_s_awburst),
        .d_s_awprot(d_s_awprot),
        .d_s_awvalid(d_s_awvalid),
        .d_s_awready(d_s_awready),
        .d_s_wdata(d_s_wdata),
        .d_s_wstrb(d_s_wstrb),
        .d_s_wlast(d_s_wlast),
        .d_s_wvalid(d_s_wvalid),
        .d_s_wready(d_s_wready),
        .d_s_bid(d_s_bid),
        .d_s_bresp(d_s_bresp),
        .d_s_bvalid(d_s_bvalid),
        .d_s_bready(d_s_bready),
        .d_s_arid(d_s_arid),
        .d_s_araddr(d_s_araddr),
        .d_s_arlen(d_s_arlen),
        .d_s_arsize(d_s_arsize),
        .d_s_arburst(d_s_arburst),
        .d_s_arprot(d_s_arprot),
        .d_s_arvalid(d_s_arvalid),
        .d_s_arready(d_s_arready),
        .d_s_rid(d_s_rid),
        .d_s_rdata(d_s_rdata),
        .d_s_rresp(d_s_rresp),
        .d_s_rlast(d_s_rlast),
        .d_s_rvalid(d_s_rvalid),
        .d_s_rready(d_s_rready)
    );

    task check;
        input condition;
        input [8*96-1:0] message;
        begin
            if (!condition) begin
                $display("ERROR: RAM_BYTES=%0d: %0s", RAM_BYTES, message);
                errors = errors + 1;
            end
        end
    endtask

    task clear_inputs;
        begin
            i_s_awid = 0;
            i_s_awaddr = 0;
            i_s_awlen = 0;
            i_s_awsize = 3'd2;
            i_s_awburst = 2'd1;
            i_s_awprot = 0;
            i_s_awvalid = 0;
            i_s_wdata = 0;
            i_s_wstrb = 0;
            i_s_wlast = 1;
            i_s_wvalid = 0;
            i_s_bready = 0;
            i_s_arid = 0;
            i_s_araddr = 0;
            i_s_arlen = 0;
            i_s_arsize = 3'd2;
            i_s_arburst = 2'd1;
            i_s_arprot = 0;
            i_s_arvalid = 0;
            i_s_rready = 0;

            d_s_awid = 0;
            d_s_awaddr = 0;
            d_s_awlen = 0;
            d_s_awsize = 3'd2;
            d_s_awburst = 2'd1;
            d_s_awprot = 0;
            d_s_awvalid = 0;
            d_s_wdata = 0;
            d_s_wstrb = 0;
            d_s_wlast = 1;
            d_s_wvalid = 0;
            d_s_bready = 0;
            d_s_arid = 0;
            d_s_araddr = 0;
            d_s_arlen = 0;
            d_s_arsize = 3'd2;
            d_s_arburst = 2'd1;
            d_s_arprot = 0;
            d_s_arvalid = 0;
            d_s_rready = 0;
        end
    endtask

    task data_write;
        input [31:0] address;
        input [31:0] data;
        input [3:0]  strobe;
        input [3:0]  length;
        input [1:0]  expected_response;
        integer beat;
        begin
            @(negedge clk);
            d_s_awaddr = address;
            d_s_awlen = length;
            d_s_awvalid = 1;
            while (!d_s_awready)
                @(negedge clk);
            @(posedge clk);
            @(negedge clk);
            d_s_awvalid = 0;

            for (beat = 0; beat <= length; beat = beat + 1) begin
                d_s_wdata = data;
                d_s_wstrb = strobe;
                d_s_wlast = (beat == length);
                d_s_wvalid = 1;
                while (!d_s_wready)
                    @(negedge clk);
                @(posedge clk);
                @(negedge clk);
            end
            d_s_wvalid = 0;

            d_s_bready = 1;
            while (!d_s_bvalid)
                @(negedge clk);
            check(d_s_bresp === expected_response,
                  "unexpected data write response");
            @(posedge clk);
            @(negedge clk);
            d_s_bready = 0;
        end
    endtask

    task data_read;
        input [31:0] address;
        input [3:0]  length;
        input [1:0]  expected_response;
        integer beat;
        begin
            @(negedge clk);
            d_s_araddr = address;
            d_s_arlen = length;
            d_s_arvalid = 1;
            d_s_rready = 1;
            while (!d_s_arready)
                @(negedge clk);
            @(posedge clk);
            @(negedge clk);
            d_s_arvalid = 0;

            for (beat = 0; beat <= length; beat = beat + 1) begin
                while (!d_s_rvalid)
                    @(negedge clk);
                if (beat == 0)
                    read_data = d_s_rdata;
                read_response = d_s_rresp;
                check(read_response === expected_response,
                      "unexpected data read response");
                @(posedge clk);
                @(negedge clk);
            end
            d_s_rready = 0;
        end
    endtask

    task instruction_read;
        input [31:0] address;
        input [31:0] expected_data;
        begin
            @(negedge clk);
            i_s_araddr = address;
            i_s_arlen = 0;
            i_s_arvalid = 1;
            i_s_rready = 1;
            while (!i_s_arready)
                @(negedge clk);
            @(posedge clk);
            @(negedge clk);
            i_s_arvalid = 0;

            while (!i_s_rvalid)
                @(negedge clk);
            check(i_s_rresp === 2'b00,
                  "unexpected instruction read response");
            check(i_s_rdata === expected_data,
                  "instruction read did not return the written word");
            @(posedge clk);
            @(negedge clk);
            i_s_rready = 0;
        end
    endtask

    initial begin
        errors = 0;
        done = 0;
        reset_n = 0;
        clear_inputs();
        repeat (5) @(posedge clk);
        reset_n = 1;
        repeat (2) @(posedge clk);

        data_write(32'h0000_0040, 32'hA1B2C3D4, 4'hF, 0, 2'b00);
        data_read(32'h2000_0040, 0, 2'b00);
        check(read_data === 32'hA1B2C3D4,
              "low and SRAM aliases did not share data");

        data_write(SRAM_BASE + LAST_WORD, 32'h55AA33CC, 4'hF, 0, 2'b00);
        data_read(LAST_WORD, 0, 2'b00);
        check(read_data === 32'h55AA33CC,
              "last RAM word write did not match");
        instruction_read(LAST_WORD, 32'h55AA33CC);

        data_write(32'h0000_0044, 32'hAABBCCDD, 4'hF, 0, 2'b00);
        data_write(32'h0000_0044, 32'h0000BE00, 4'b0011, 0, 2'b00);
        data_read(SRAM_BASE + 32'h44, 0, 2'b00);
        check(read_data === 32'hAABBBE00,
              "partial write strobes changed the wrong bytes");

        data_read(RAM_BYTES, 0, 2'b10);
        data_read(SRAM_BASE + RAM_BYTES, 0, 2'b10);
        data_read(LAST_WORD, 1, 2'b10);
        data_write(LAST_WORD, 32'hDEADBEEF, 4'hF, 1, 2'b10);

        done = 1;
    end
endmodule
