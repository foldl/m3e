`timescale 1ns/1ps

module tb_m3_axi4_register_slave;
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

    wire reg_req;
    wire reg_we;
    wire [31:0] reg_addr;
    wire [31:0] reg_wdata;
    wire [3:0] reg_wstrb;
    wire reg_ready;
    wire reg_error;
    reg [31:0] register_q = 32'b0;
    reg force_error = 1'b0;
    integer access_count = 0;

    assign reg_ready = reg_req && !force_error;
    assign reg_error = reg_req && force_error;

    m3_axi4_register_slave dut (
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
        .reg_req(reg_req),
        .reg_we(reg_we),
        .reg_addr(reg_addr),
        .reg_wdata(reg_wdata),
        .reg_wstrb(reg_wstrb),
        .reg_rdata(register_q),
        .reg_ready(reg_ready),
        .reg_error(reg_error)
    );

    always @(posedge clk) begin
        if (reg_req && (reg_ready || reg_error)) begin
            access_count <= access_count + 1;
            if (reg_we && reg_ready)
                register_q <= reg_wdata;
        end
    end

    task fail;
        input [8*80-1:0] message;
        begin
            $display("FAIL: %0s", message);
            $finish;
        end
    endtask

    task axi_write;
        input [31:0] address;
        input [31:0] data;
        input split_channels;
        input [3:0] strobes;
        input last;
        input [3:0] burst_length;
        begin
            awaddr = address;
            awlen = burst_length;
            awsize = 3'b010;
            awburst = 2'b01;
            wdata = data;
            wstrb = strobes;
            wlast = last;
            if (split_channels) begin
                awvalid = 1'b1;
                @(posedge clk);
                while (!awready) @(posedge clk);
                awvalid = 1'b0;
                repeat (2) @(posedge clk);
                wvalid = 1'b1;
                @(posedge clk);
                while (!wready) @(posedge clk);
                wvalid = 1'b0;
            end else begin
                awvalid = 1'b1;
                wvalid = 1'b1;
                @(posedge clk);
                while (!(awready && wready)) @(posedge clk);
                awvalid = 1'b0;
                wvalid = 1'b0;
            end
            wait (bvalid);
            @(negedge clk);
        end
    endtask

    task axi_read;
        input [31:0] address;
        output [31:0] data;
        begin
            araddr = address;
            arvalid = 1'b1;
            @(posedge clk);
            while (!arready) @(posedge clk);
            arvalid = 1'b0;
            wait (rvalid);
            data = rdata;
            @(negedge clk);
        end
    endtask

    task axi_read_with_attrs;
        input [0:0]  read_id;
        input [31:0] address;
        input [3:0]  burst_length;
        input [2:0]  transfer_size;
        input [1:0]  burst_type;
        begin
            arid = read_id;
            araddr = address;
            arlen = burst_length;
            arsize = transfer_size;
            arburst = burst_type;
            arvalid = 1'b1;
            @(posedge clk);
            while (!arready) @(posedge clk);
            arvalid = 1'b0;
            wait (rvalid);
            @(negedge clk);
        end
    endtask

    reg [31:0] read_value;
    integer accesses_before;
    initial begin
        repeat (3) @(posedge clk);
        reset_n = 1'b1;
        repeat (2) @(posedge clk);

        axi_write(32'h0000_0020, 32'hA5C3_1234,
                  1'b1, 4'hF, 1'b1, 4'd0);
        if (bresp != 2'b00 || register_q !== 32'hA5C3_1234)
            fail("split AW/W write did not complete");

        axi_read(32'h0000_0020, read_value);
        if (rresp != 2'b00 || !rlast || read_value !== 32'hA5C3_1234)
            fail("read response payload or status mismatch");

        accesses_before = access_count;
        axi_write(32'h0000_0020, 32'hFFFF_FFFF,
                  1'b0, 4'hF, 1'b0, 4'd0);
        if (bresp != 2'b10 || access_count != accesses_before ||
            register_q !== 32'hA5C3_1234) begin
            $display("DEBUG missing last resp=%b accesses=%0d before=%0d reg=%08h",
                     bresp, access_count, accesses_before, register_q);
            fail("missing WLAST did not return SLVERR");
        end

        accesses_before = access_count;
        axi_write(32'h0000_0020, 32'h0000_0002,
                  1'b0, 4'hF, 1'b1, 4'd1);
        if (bresp != 2'b10 || access_count != accesses_before ||
            register_q !== 32'hA5C3_1234) begin
            $display("DEBUG bad length resp=%b accesses=%0d before=%0d reg=%08h",
                     bresp, access_count, accesses_before, register_q);
            fail("illegal write length reached the peripheral");
        end

        accesses_before = access_count;
        axi_read_with_attrs(1'b0, 32'h0000_0020,
                            4'd1, 3'b010, 2'b01);
        if (rresp != 2'b10 || access_count != accesses_before)
            fail("illegal read length reached the peripheral");
        accesses_before = access_count;
        axi_read_with_attrs(1'b0, 32'h0000_0020,
                            4'd0, 3'b001, 2'b01);
        if (rresp != 2'b10 || access_count != accesses_before)
            fail("illegal read size reached the peripheral");
        accesses_before = access_count;
        axi_read_with_attrs(1'b0, 32'h0000_0020,
                            4'd0, 3'b010, 2'b00);
        if (rresp != 2'b10 || access_count != accesses_before)
            fail("illegal read burst type reached the peripheral");
        accesses_before = access_count;
        axi_read_with_attrs(1'b1, 32'h0000_0020,
                            4'd0, 3'b010, 2'b01);
        if (rresp != 2'b10 || access_count != accesses_before)
            fail("illegal read ID reached the peripheral");
        accesses_before = access_count;
        axi_read_with_attrs(1'b0, 32'h0000_0022,
                            4'd0, 3'b010, 2'b01);
        if (rresp != 2'b10 || access_count != accesses_before)
            fail("unaligned read reached the peripheral");

        force_error = 1'b1;
        axi_write(32'h0000_0020, 32'h0000_0001,
                  1'b0, 4'hF, 1'b1, 4'd0);
        if (bresp != 2'b10)
            fail("register-side write error did not return SLVERR");
        force_error = 1'b0;

        $display("PASS: AXI4 register slave write/read/error behavior");
        $finish;
    end

    initial begin
        repeat (200) @(posedge clk);
        fail("timeout");
    end
endmodule
