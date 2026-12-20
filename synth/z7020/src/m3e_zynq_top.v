`timescale 1ns/1ps

// Zynq-7020 programmable-logic top for the M3E SoC.
//
// This board top uses the same AHB-Lite CPU/memory profile as the verified
// Tang-20K W25Q64 bring-up. The data AHB fabric arbitrates CPU and DAP memory
// accesses, routes QSPI registers and the flash XIP window, and reaches the
// two-bank Xilinx XPM RAM for ordinary program/data accesses.
module m3e_zynq_top (
    input  wire        clk,
    input  wire        reset_n,

    output wire        uart_txd,
    input  wire        uart_rxd,

    output wire        spi_sclk,
    output wire        spi_cs_n,
    inout  wire [3:0]  spi_io,

    input  wire        swclk,
    inout  wire        swdio
);
    wire        sys_reset_n;
    wire [15:0] irq;
    wire        uart_irq;
    wire        qspi_irq;
    wire        gpio_irq;

    wire [31:0] i_haddr;
    wire [2:0]  i_hsize;
    wire [1:0]  i_htrans;
    wire        i_hwrite;
    wire [31:0] i_hwdata;
    wire [3:0]  i_hstrb;
    wire        i_hreadyout;
    wire        i_hresp;
    wire [31:0] i_hrdata;
    wire        i_boot_hreadyout;
    wire        i_boot_hresp;
    wire [31:0] i_boot_hrdata;
    wire        i_ram_hreadyout;
    wire        i_ram_hresp;
    wire [31:0] i_ram_hrdata;

    wire [31:0] d_haddr;
    wire [2:0]  d_hsize;
    wire [1:0]  d_htrans;
    wire        d_hwrite;
    wire [31:0] d_hwdata;
    wire [3:0]  d_hstrb;
    wire        d_hreadyout;
    wire        d_hresp;
    wire [31:0] d_hrdata;
    wire        d_boot_hreadyout;
    wire        d_boot_hresp;
    wire [31:0] d_boot_hrdata;
    wire        d_ram_hreadyout;
    wire        d_ram_hresp;
    wire [31:0] d_ram_hrdata;

    wire        apb_psel;
    wire        apb_penable;
    wire        apb_pwrite;
    wire [31:0] apb_paddr;
    wire [31:0] apb_pwdata;
    wire [3:0]  apb_pstrb;
    wire        apb_pready;
    wire [31:0] apb_prdata;
    wire        apb_pslverr;

    wire [3:0]  spi_io_out;
    wire [3:0]  spi_io_oe;
    wire [3:0]  spi_io_in;

    wire [31:0] gpio_pad;

    // A bitstream-initialized RAM owns the low vector window. Its data port is
    // writable, allowing DAP to replace the bootloader without rebuilding the
    // FPGA image. The larger system RAM is mapped only at 0x2000_0000.
    wire i_boot_selected = (i_haddr[31:12] == 20'b0);
    wire d_boot_selected = (d_haddr[31:12] == 20'b0);

    assign i_hreadyout = i_boot_selected ? i_boot_hreadyout : i_ram_hreadyout;
    assign i_hresp     = i_boot_selected ? i_boot_hresp : i_ram_hresp;
    assign i_hrdata    = i_boot_selected ? i_boot_hrdata : i_ram_hrdata;
    assign d_hreadyout = d_boot_selected ? d_boot_hreadyout : d_ram_hreadyout;
    assign d_hresp     = d_boot_selected ? d_boot_hresp : d_ram_hresp;
    assign d_hrdata    = d_boot_selected ? d_boot_hrdata : d_ram_hrdata;

    // M19 supplies 40 MHz. The SoC uses a divide-by-two fabric clock routed
    // through a global buffer so implementation stays comfortably below the
    // board's 20 MHz system-clock target.
    reg clk_div2_q = 1'b0;
    always @(posedge clk)
        clk_div2_q <= ~clk_div2_q;

    wire clk_sys;
    BUFG sys_clock_buffer (
        .I(clk_div2_q),
        .O(clk_sys)
    );

    // G21 is an active-low board reset. Assertion is asynchronous; the
    // two-stage synchronizer and release counter keep deassertion aligned to
    // clk_sys and hold the SoC in reset for eight clocks after each release.
    (* ASYNC_REG = "TRUE" *) reg [1:0] reset_sync_q = 2'b00;
    (* ASYNC_REG = "TRUE" *) reg [7:0] reset_release_q = 8'h00;
    always @(posedge clk_sys or negedge reset_n) begin
        if (!reset_n) begin
            reset_sync_q    <= 2'b00;
            reset_release_q <= 8'h00;
        end else begin
            reset_sync_q <= {reset_sync_q[0], 1'b1};
            if (reset_sync_q[1]) begin
                if (!(&reset_release_q))
                    reset_release_q <= {reset_release_q[6:0], 1'b1};
            end else begin
                reset_release_q <= 8'h00;
            end
        end
    end
    assign sys_reset_n = &reset_release_q;

    assign irq = {13'b0, gpio_irq, qspi_irq, uart_irq};
    assign spi_io_in = spi_io;
    assign spi_io[0] = spi_io_oe[0] ? spi_io_out[0] : 1'bz;
    assign spi_io[1] = spi_io_oe[1] ? spi_io_out[1] : 1'bz;
    assign spi_io[2] = spi_io_oe[2] ? spi_io_out[2] : 1'bz;
    assign spi_io[3] = spi_io_oe[3] ? spi_io_out[3] : 1'bz;

    // No external APB fallback is connected. Returning an error prevents a
    // software access to an unmapped address from hanging indefinitely.
    assign apb_pready  = 1'b1;
    assign apb_prdata  = 32'b0;
    assign apb_pslverr = apb_psel && apb_penable;

    assign gpio_pad = 32'bz;

    cortex_m3_soc_ahb #(
        .ENABLE_MPU(1'b0),
        .ENABLE_DEBUG(1'b1),
        .ENABLE_TRACE(1'b0),
        .ENABLE_CACHES(1'b1),
        .ENABLE_DCACHE(1'b0),
        .ENABLE_QSPI_FLASH(1'b1),
        // The dedicated 3Bh line reader uses the same conservative divider
        // as the hardware-proven Tang transport: 385 kHz at 20 MHz.
        .FLASH_CLOCK_DIV(26),
        // Only flash XIP benefits from caching. Boot RAM and system RAM stay
        // directly executable and immediately coherent with DAP updates.
        .CACHE_FLASH_ONLY(1)
    ) soc (
        .clk(clk_sys),
        .reset_n(sys_reset_n),
        .irq(irq),
        .event_in(|irq),

        .m_ahb_i_haddr(i_haddr),
        .m_ahb_i_hsize(i_hsize),
        .m_ahb_i_htrans(i_htrans),
        .m_ahb_i_hwrite(i_hwrite),
        .m_ahb_i_hwdata(i_hwdata),
        .m_ahb_i_hstrb(i_hstrb),
        .m_ahb_i_hready(i_hreadyout),
        .m_ahb_i_hresp(i_hresp),
        .m_ahb_i_hrdata(i_hrdata),

        .m_ahb_d_haddr(d_haddr),
        .m_ahb_d_hsize(d_hsize),
        .m_ahb_d_htrans(d_htrans),
        .m_ahb_d_hwrite(d_hwrite),
        .m_ahb_d_hwdata(d_hwdata),
        .m_ahb_d_hstrb(d_hstrb),
        .m_ahb_d_hready(d_hreadyout),
        .m_ahb_d_hresp(d_hresp),
        .m_ahb_d_hrdata(d_hrdata),

        .m_apb_psel(apb_psel),
        .m_apb_penable(apb_penable),
        .m_apb_pwrite(apb_pwrite),
        .m_apb_paddr(apb_paddr),
        .m_apb_pwdata(apb_pwdata),
        .m_apb_pstrb(apb_pstrb),
        .m_apb_pready(apb_pready),
        .m_apb_prdata(apb_prdata),
        .m_apb_pslverr(apb_pslverr),

        .uart_txd(uart_txd),
        .uart_rxd(uart_rxd),
        .uart_irq(uart_irq),

        .qspi_sclk(spi_sclk),
        .qspi_cs_n(spi_cs_n),
        .qspi_io_out(spi_io_out),
        .qspi_io_oe(spi_io_oe),
        .qspi_io_in(spi_io_in),
        .qspi_irq(qspi_irq),

        .gpio_pad(gpio_pad),
        .gpio_irq(gpio_irq),

        .dbg_psel(1'b0),
        .dbg_penable(1'b0),
        .dbg_pwrite(1'b0),
        .dbg_paddr(32'b0),
        .dbg_pwdata(32'b0),
        .dbg_pstrb(4'b0),

        .swclk(swclk),
        .swdio(swdio),
        .tck(1'b0),
        .tms(1'b0),
        .tdi(1'b0),
        .trace_ready(1'b1)
    );

    m3e_zynq_boot_ram #(
        .BOOT_INIT_FILE("../../src/bootloader.mem")
    ) boot_ram (
        .clk(clk_sys),
        .reset_n(sys_reset_n),

        .i_s_ahb_haddr(i_haddr),
        .i_s_ahb_hsize(i_hsize),
        .i_s_ahb_htrans(i_htrans & {2{i_boot_selected}}),
        .i_s_ahb_hwrite(i_hwrite),
        .i_s_ahb_hprot(4'b0010),
        .i_s_ahb_hwdata(32'b0),
        .i_s_ahb_hstrb(4'b0),
        .i_s_ahb_hready(i_boot_hreadyout),
        .i_s_ahb_hreadyout(i_boot_hreadyout),
        .i_s_ahb_hresp(i_boot_hresp),
        .i_s_ahb_hrdata(i_boot_hrdata),

        .d_s_ahb_haddr(d_haddr),
        .d_s_ahb_hsize(d_hsize),
        .d_s_ahb_htrans(d_htrans & {2{d_boot_selected}}),
        .d_s_ahb_hwrite(d_hwrite),
        .d_s_ahb_hprot(4'b0011),
        .d_s_ahb_hwdata(d_hwdata),
        .d_s_ahb_hstrb(d_hstrb),
        .d_s_ahb_hready(d_boot_hreadyout),
        .d_s_ahb_hreadyout(d_boot_hreadyout),
        .d_s_ahb_hresp(d_boot_hresp),
        .d_s_ahb_hrdata(d_boot_hrdata)
    );

    m3_ahb_lite_dual_port_ram #(
        .FIRMWARE_HEX("none"),
        .RAM_BYTES(32768),
        .LOAD_FIRMWARE(1'b0),
        .ENABLE_LOW_ALIAS(1'b0),
        .ENABLE_HIGH_ALIAS(1'b1)
    ) memory (
        .clk(clk_sys),
        .reset_n(sys_reset_n),

        .i_s_ahb_haddr(i_haddr),
        .i_s_ahb_hsize(i_hsize),
        .i_s_ahb_htrans(i_htrans & {2{!i_boot_selected}}),
        .i_s_ahb_hwrite(i_hwrite),
        .i_s_ahb_hwdata(i_hwdata),
        .i_s_ahb_hstrb(i_hstrb),
        .i_s_ahb_hready(i_ram_hreadyout),
        .i_s_ahb_hreadyout(i_ram_hreadyout),
        .i_s_ahb_hresp(i_ram_hresp),
        .i_s_ahb_hrdata(i_ram_hrdata),

        .d_s_ahb_haddr(d_haddr),
        .d_s_ahb_hsize(d_hsize),
        .d_s_ahb_htrans(d_htrans & {2{!d_boot_selected}}),
        .d_s_ahb_hwrite(d_hwrite),
        .d_s_ahb_hwdata(d_hwdata),
        .d_s_ahb_hstrb(d_hstrb),
        .d_s_ahb_hready(d_ram_hreadyout),
        .d_s_ahb_hreadyout(d_ram_hreadyout),
        .d_s_ahb_hresp(d_ram_hresp),
        .d_s_ahb_hrdata(d_ram_hrdata)
    );
endmodule
