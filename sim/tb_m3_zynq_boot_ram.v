`timescale 1ns/1ps

module tb_m3_zynq_boot_ram;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg reset_n = 1'b0;

    reg [31:0] i_haddr = 32'b0;
    reg [2:0]  i_hsize = 3'b010;
    reg [1:0]  i_htrans = 2'b00;
    reg        i_hwrite = 1'b0;
    wire       i_ready;
    wire       i_resp;
    wire [31:0] i_rdata;

    reg [31:0] d_haddr = 32'b0;
    reg [2:0]  d_hsize = 3'b010;
    reg [1:0]  d_htrans = 2'b00;
    reg        d_hwrite = 1'b0;
    reg [31:0] d_hwdata = 32'b0;
    reg [3:0]  d_hstrb = 4'b0;
    wire       d_ready;
    wire       d_resp;
    wire [31:0] d_rdata;

    m3e_zynq_boot_ram #(
        .BOOT_INIT_FILE("synth/z7020/src/bootloader.mem")
    ) dut (
        .clk(clk),
        .reset_n(reset_n),
        .i_s_ahb_haddr(i_haddr),
        .i_s_ahb_hsize(i_hsize),
        .i_s_ahb_htrans(i_htrans),
        .i_s_ahb_hwrite(i_hwrite),
        .i_s_ahb_hprot(4'b0010),
        .i_s_ahb_hwdata(32'b0),
        .i_s_ahb_hstrb(4'b0),
        .i_s_ahb_hready(i_ready),
        .i_s_ahb_hreadyout(i_ready),
        .i_s_ahb_hresp(i_resp),
        .i_s_ahb_hrdata(i_rdata),
        .d_s_ahb_haddr(d_haddr),
        .d_s_ahb_hsize(d_hsize),
        .d_s_ahb_htrans(d_htrans),
        .d_s_ahb_hwrite(d_hwrite),
        .d_s_ahb_hprot(4'b0011),
        .d_s_ahb_hwdata(d_hwdata),
        .d_s_ahb_hstrb(d_hstrb),
        .d_s_ahb_hready(d_ready),
        .d_s_ahb_hreadyout(d_ready),
        .d_s_ahb_hresp(d_resp),
        .d_s_ahb_hrdata(d_rdata)
    );

    task i_read;
        input [31:0] address;
        output [31:0] data;
        output error;
        begin
            @(negedge clk);
            i_haddr = address;
            i_htrans = 2'b10;
            @(posedge clk);
            @(negedge clk);
            i_htrans = 2'b00;
            while (!i_ready)
                @(negedge clk);
            data = i_rdata;
            error = i_resp;
            @(posedge clk);
        end
    endtask

    task d_read;
        input [31:0] address;
        output [31:0] data;
        output error;
        begin
            @(negedge clk);
            d_haddr = address;
            d_htrans = 2'b10;
            @(posedge clk);
            @(negedge clk);
            d_htrans = 2'b00;
            while (!d_ready)
                @(negedge clk);
            data = d_rdata;
            error = d_resp;
            @(posedge clk);
        end
    endtask

    task d_write;
        input [31:0] address;
        input [31:0] data;
        input [3:0] strobes;
        output error;
        begin
            @(negedge clk);
            d_haddr = address;
            d_htrans = 2'b10;
            d_hwrite = 1'b1;
            d_hwdata = data;
            d_hstrb = strobes;
            @(posedge clk);
            @(negedge clk);
            d_htrans = 2'b00;
            while (!d_ready)
                @(negedge clk);
            error = d_resp;
            @(posedge clk);
            @(negedge clk);
            d_hwrite = 1'b0;
            d_hstrb = 4'b0;
        end
    endtask

    reg [31:0] value;
    reg error;

    initial begin
        repeat (3) @(posedge clk);
        reset_n = 1'b1;

        // The bitstream initialization contains the normal Flash bootloader.
        i_read(32'h00, value, error);
        if (error || (value !== 32'h2000_8000))
            $fatal(1, "boot RAM stack vector mismatch");

        i_read(32'h04, value, error);
        if (error || (value[0] !== 1'b1) ||
            (value < 32'h08) || (value >= 32'h1000))
            $fatal(1, "boot RAM reset vector is not a Thumb boot entry");

        // A DAP-style data write updates both instruction and data views.
        d_write(32'h200, 32'h1234_5678, 4'hF, error);
        if (error)
            $fatal(1, "boot RAM data write failed");
        i_read(32'h200, value, error);
        if (error || (value !== 32'h1234_5678))
            $fatal(1, "instruction view did not see the boot RAM write");
        d_read(32'h200, value, error);
        if (error || (value !== 32'h1234_5678))
            $fatal(1, "data view did not see the boot RAM write");

        // Byte strobes update only their selected lanes.
        d_write(32'h200, 32'hAABB_CCDD, 4'b0101, error);
        if (error)
            $fatal(1, "partial boot RAM write failed");
        d_read(32'h200, value, error);
        if (error || (value !== 32'h12BB_56DD))
            $fatal(1, "partial boot RAM write merged incorrectly");

        // A core reset leaves the updated RAM contents intact.
        reset_n = 1'b0;
        repeat (2) @(posedge clk);
        reset_n = 1'b1;
        repeat (2) @(posedge clk);
        i_read(32'h200, value, error);
        if (error || (value !== 32'h12BB_56DD))
            $fatal(1, "boot RAM update did not survive reset");

        // The dedicated boot window does not alias the system RAM address.
        d_read(32'h2000_0200, value, error);
        if (!error)
            $fatal(1, "boot RAM unexpectedly aliased 0x20000000");
        i_read(32'h1000, value, error);
        if (!error)
            $fatal(1, "boot RAM window overflow did not return an error");

        $display(
            "PASS: initialized boot RAM supports executing and DAP-updatable code"
        );
        $finish;
    end
endmodule
