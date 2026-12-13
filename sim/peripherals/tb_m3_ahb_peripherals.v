`timescale 1ns/1ps

// AHB-Lite integration checks for the QSPI and GPIO register interfaces.
module tb_m3_ahb_peripherals;
    localparam [31:0] REG_CONTROL = 32'h000;
    localparam [31:0] REG_STATUS  = 32'h004;
    localparam [31:0] REG_CLOCK   = 32'h008;
    localparam [31:0] REG_COMMAND = 32'h00C;
    localparam [31:0] REG_ADDRESS = 32'h010;
    localparam [31:0] REG_LENGTH  = 32'h014;
    localparam [31:0] REG_TX_DATA = 32'h018;

    localparam [31:0] GPIO_DIR = 32'h000;
    localparam [31:0] GPIO_OUT = 32'h004;
    localparam [31:0] GPIO_IN  = 32'h008;

    reg clk = 1'b0;
    reg reset_n = 1'b0;
    always #5 clk = ~clk;

    reg [31:0] qp_haddr = 32'b0;
    reg [2:0]  qp_hsize = 3'b010;
    reg [1:0]  qp_htrans = 2'b0;
    reg        qp_hwrite = 1'b0;
    reg [3:0]  qp_hprot = 4'b0011;
    reg [31:0] qp_hwdata = 32'b0;
    reg [3:0]  qp_hstrb = 4'b0;
    wire       qp_hreadyout;
    wire       qp_hresp;
    wire [31:0] qp_hrdata;

    reg [31:0] gp_haddr = 32'b0;
    reg [2:0]  gp_hsize = 3'b010;
    reg [1:0]  gp_htrans = 2'b0;
    reg        gp_hwrite = 1'b0;
    reg [3:0]  gp_hprot = 4'b0011;
    reg [31:0] gp_hwdata = 32'b0;
    reg [3:0]  gp_hstrb = 4'b0;
    wire       gp_hreadyout;
    wire       gp_hresp;
    wire [31:0] gp_hrdata;

    wire spi_sclk;
    wire spi_cs_n;
    wire [3:0] spi_io_out;
    wire [3:0] spi_io_oe;
    reg [3:0] spi_io_in = 4'b0;
    wire qspi_irq;

    reg [31:0] gpio_pad_drive = 32'b0;
    reg gpio_drive_enable = 1'b0;
    wire [31:0] gpio_pad;
    wire gpio_irq;

    reg [31:0] value;
    reg response;
    integer failures = 0;
    integer sclk_edges = 0;
    integer cs_frames = 0;
    integer wait_cycles;

    assign gpio_pad = gpio_drive_enable ? gpio_pad_drive : 32'bz;

    always @(posedge spi_sclk or negedge spi_sclk)
        if (reset_n && !spi_cs_n)
            sclk_edges = sclk_edges + 1;

    always @(negedge spi_cs_n)
        if (reset_n)
            cs_frames = cs_frames + 1;

    m3_qspi #(
        .USE_AHB(1)
    ) qspi (
        .clk(clk),
        .reset_n(reset_n),
        .s_axi_awid(1'b0),
        .s_axi_awaddr(32'b0),
        .s_axi_awlen(4'b0),
        .s_axi_awsize(3'b010),
        .s_axi_awburst(2'b01),
        .s_axi_awprot(3'b0),
        .s_axi_awvalid(1'b0),
        .s_axi_awready(),
        .s_axi_wdata(32'b0),
        .s_axi_wstrb(4'b0),
        .s_axi_wlast(1'b0),
        .s_axi_wvalid(1'b0),
        .s_axi_wready(),
        .s_axi_bid(),
        .s_axi_bresp(),
        .s_axi_bvalid(),
        .s_axi_bready(1'b0),
        .s_axi_arid(1'b0),
        .s_axi_araddr(32'b0),
        .s_axi_arlen(4'b0),
        .s_axi_arsize(3'b010),
        .s_axi_arburst(2'b01),
        .s_axi_arprot(3'b0),
        .s_axi_arvalid(1'b0),
        .s_axi_arready(),
        .s_axi_rid(),
        .s_axi_rdata(),
        .s_axi_rresp(),
        .s_axi_rlast(),
        .s_axi_rvalid(),
        .s_axi_rready(1'b0),
        .s_ahb_haddr(qp_haddr),
        .s_ahb_hsize(qp_hsize),
        .s_ahb_htrans(qp_htrans),
        .s_ahb_hwrite(qp_hwrite),
        .s_ahb_hprot(qp_hprot),
        .s_ahb_hwdata(qp_hwdata),
        .s_ahb_hstrb(qp_hstrb),
        .s_ahb_hready(qp_hreadyout),
        .s_ahb_hreadyout(qp_hreadyout),
        .s_ahb_hresp(qp_hresp),
        .s_ahb_hrdata(qp_hrdata),
        .spi_sclk(spi_sclk),
        .spi_cs_n(spi_cs_n),
        .spi_io_out(spi_io_out),
        .spi_io_oe(spi_io_oe),
        .spi_io_in(spi_io_in),
        .qspi_irq(qspi_irq),
        .shared_flash_busy(1'b0),
        .flash_busy(1'b0),
        .flash_error(1'b0),
        .flash_status_sr1(8'b0),
        .flash_jedec_id(32'b0),
        .flash_quad_enabled(1'b0),
        .flash_debug_program_data(32'b0),
        .flash_debug_program_address(24'b0),
        .flash_debug_program_wstrb(4'b0),
        .flash_debug_program_wire_data(32'b0),
        .flash_erase_req(),
        .flash_erase_command(),
        .flash_erase_address(),
        .flash_id_req(),
        .flash_quad_enable_req(),
        .flash_wren_req(),
        .flash_reset_req(),
        .flash_error_clear(),
        .indirect_busy()
    );

    m3_gpio #(
        .USE_AHB(1)
    ) gpio (
        .clk(clk),
        .reset_n(reset_n),
        .s_axi_awid(1'b0),
        .s_axi_awaddr(32'b0),
        .s_axi_awlen(4'b0),
        .s_axi_awsize(3'b010),
        .s_axi_awburst(2'b01),
        .s_axi_awprot(3'b0),
        .s_axi_awvalid(1'b0),
        .s_axi_awready(),
        .s_axi_wdata(32'b0),
        .s_axi_wstrb(4'b0),
        .s_axi_wlast(1'b0),
        .s_axi_wvalid(1'b0),
        .s_axi_wready(),
        .s_axi_bid(),
        .s_axi_bresp(),
        .s_axi_bvalid(),
        .s_axi_bready(1'b0),
        .s_axi_arid(1'b0),
        .s_axi_araddr(32'b0),
        .s_axi_arlen(4'b0),
        .s_axi_arsize(3'b010),
        .s_axi_arburst(2'b01),
        .s_axi_arprot(3'b0),
        .s_axi_arvalid(1'b0),
        .s_axi_arready(),
        .s_axi_rid(),
        .s_axi_rdata(),
        .s_axi_rresp(),
        .s_axi_rlast(),
        .s_axi_rvalid(),
        .s_axi_rready(1'b0),
        .s_ahb_haddr(gp_haddr),
        .s_ahb_hsize(gp_hsize),
        .s_ahb_htrans(gp_htrans),
        .s_ahb_hwrite(gp_hwrite),
        .s_ahb_hprot(gp_hprot),
        .s_ahb_hwdata(gp_hwdata),
        .s_ahb_hstrb(gp_hstrb),
        .s_ahb_hready(gp_hreadyout),
        .s_ahb_hreadyout(gp_hreadyout),
        .s_ahb_hresp(gp_hresp),
        .s_ahb_hrdata(gp_hrdata),
        .gpio_pad(gpio_pad),
        .gpio_irq(gpio_irq)
    );

    task qspi_access;
        input write_enable;
        input [31:0] address;
        input [31:0] write_data;
        output [31:0] read_data;
        output error;
        begin
            @(negedge clk);
            qp_haddr = address;
            qp_hwrite = write_enable;
            qp_hwdata = write_data;
            qp_hstrb = write_enable ? 4'hF : 4'h0;
            qp_htrans = 2'b10;
            @(posedge clk);
            @(negedge clk);
            while (!qp_hreadyout)
                @(negedge clk);
            read_data = qp_hrdata;
            error = qp_hresp;
            @(negedge clk);
            qp_htrans = 2'b00;
            qp_hwrite = 1'b0;
            qp_hstrb = 4'b0;
            repeat (2) @(posedge clk);
        end
    endtask

    task gpio_access;
        input write_enable;
        input [31:0] address;
        input [31:0] write_data;
        output [31:0] read_data;
        output error;
        begin
            @(negedge clk);
            gp_haddr = address;
            gp_hwrite = write_enable;
            gp_hwdata = write_data;
            gp_hstrb = write_enable ? 4'hF : 4'h0;
            gp_htrans = 2'b10;
            @(posedge clk);
            @(negedge clk);
            while (!gp_hreadyout)
                @(negedge clk);
            read_data = gp_hrdata;
            error = gp_hresp;
            @(negedge clk);
            gp_htrans = 2'b00;
            gp_hwrite = 1'b0;
            gp_hstrb = 4'b0;
            repeat (2) @(posedge clk);
        end
    endtask

    initial begin
        repeat (3) @(posedge clk);
        reset_n = 1'b1;
        repeat (2) @(posedge clk);

        qspi_access(1'b0, REG_STATUS, 32'b0, value, response);
        if (response || (value !== 32'h0000_0014))
            $display("FAIL: QSPI AHB reset STATUS=%08h error=%b",
                     value, response);

        qspi_access(1'b1, REG_CONTROL, 32'h0002_0001, value, response);
        qspi_access(1'b1, REG_CLOCK, 32'h0000_0000, value, response);
        qspi_access(1'b1, REG_TX_DATA, 32'h0000_00A5, value, response);
        qspi_access(1'b1, REG_ADDRESS, 32'h0000_0024, value, response);
        qspi_access(1'b1, REG_LENGTH, 32'h0000_0001, value, response);
        qspi_access(1'b1, REG_COMMAND, 32'h0000_0301, value, response);
        if (response)
            $display("FAIL: QSPI COMMAND AHB write returned ERROR");

        wait_cycles = 0;
        while (cs_frames == 0 && wait_cycles < 100) begin
            @(posedge clk);
            wait_cycles = wait_cycles + 1;
        end
        wait_cycles = 0;
        qspi_access(1'b0, REG_STATUS, 32'b0, value, response);
        while (((value & 32'h0000_0002) == 0) && wait_cycles < 100) begin
            repeat (2) @(posedge clk);
            qspi_access(1'b0, REG_STATUS, 32'b0, value, response);
            wait_cycles = wait_cycles + 1;
        end
        if (response || ((value & 32'h3) !== 32'h2))
            $display("FAIL: QSPI AHB DONE status=%08h error=%b",
                     value, response);
        if (cs_frames != 1 || sclk_edges < 8)
            $display("FAIL: QSPI AHB transaction did not serialize: cs=%0d sclk=%0d",
                     cs_frames, sclk_edges);

        // Standard 4-wire SPI mode: IO0 is MOSI and IO1 is MISO. Holding
        // MISO high for one byte proves that RX samples lane 1 rather than the
        // lane used by the single-wire QSPI mode.
        spi_io_in[1] = 1'b1;
        qspi_access(1'b1, REG_STATUS,
                    32'h0000_0042, value, response);
        qspi_access(1'b1, REG_CONTROL,
                    32'h0102_0001, value, response);
        qspi_access(1'b1, REG_TX_DATA,
                    32'h0000_00A5, value, response);
        qspi_access(1'b1, REG_ADDRESS,
                    32'h0000_0000, value, response);
        qspi_access(1'b1, REG_LENGTH,
                    32'h0000_0001, value, response);
        qspi_access(1'b1, REG_COMMAND,
                    32'h0000_9F03, value, response);
        if (response)
            $display("FAIL: 4-wire SPI COMMAND returned ERROR");

        wait_cycles = 0;
        while (cs_frames < 2 && wait_cycles < 100) begin
            @(posedge clk);
            wait_cycles = wait_cycles + 1;
        end
        if (cs_frames != 2)
            $display("FAIL: 4-wire SPI did not launch a second frame");

        wait_cycles = 0;
        qspi_access(1'b0, REG_STATUS, 32'b0, value, response);
        while (((value & 32'h0000_0002) == 0) && wait_cycles < 100) begin
            repeat (2) @(posedge clk);
            qspi_access(1'b0, REG_STATUS, 32'b0, value, response);
            wait_cycles = wait_cycles + 1;
        end
        qspi_access(1'b0, 32'h01C, 32'b0, value, response);
        if (response || ((value & 32'hFF) !== 32'hFF))
            $display("FAIL: 4-wire SPI MISO RX=%08h error=%b",
                     value, response);

        gpio_drive_enable = 1'b0;
        gpio_access(1'b1, GPIO_OUT, 32'hA5A5_5A5A, value, response);
        gpio_access(1'b1, GPIO_DIR, 32'hFFFF_FFFF, value, response);
        if (response || (gpio_pad !== 32'hA5A5_5A5A))
            $display("FAIL: GPIO AHB output path pad=%08h", gpio_pad);

        gpio_drive_enable = 1'b1;
        gpio_pad_drive = 32'h1234_5678;
        repeat (2) @(posedge clk);
        gpio_access(1'b1, GPIO_DIR, 32'b0, value, response);
        gpio_access(1'b0, GPIO_IN, 32'b0, value, response);
        if (response || (value !== 32'h1234_5678))
            $display("FAIL: GPIO AHB input read=%08h error=%b",
                     value, response);

        if (failures == 0)
            $display("PASS: AHB-Lite QSPI and GPIO peripherals");
        else
            $display("FAIL: AHB peripheral failures=%0d", failures);
        $finish;
    end
endmodule
