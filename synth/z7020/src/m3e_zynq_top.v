`timescale 1ns/1ps

// Zynq-7020 programmable-logic top for the M3E-4 SoC.
module m3e_zynq_top (
    input  wire        clk,

    output wire        uart_txd,
    input  wire        uart_rxd,

    output wire        spi_sclk,
    output wire        spi_cs_n,
    inout  wire [3:0]  spi_io,

    input  wire        swclk,
    inout  wire        swdio,

    output wire [7:0]  debug
);
    wire        sys_reset_n;
    wire [15:0] irq;
    wire        uart_irq;
    wire        qspi_irq;
    wire        gpio_irq;

    wire [0:0]  i_awid;
    wire [31:0] i_awaddr;
    wire [3:0]  i_awlen;
    wire [2:0]  i_awsize;
    wire [1:0]  i_awburst;
    wire [2:0]  i_awprot;
    wire        i_awvalid;
    wire        i_awready;
    wire [31:0] i_wdata;
    wire [3:0]  i_wstrb;
    wire        i_wlast;
    wire        i_wvalid;
    wire        i_wready;
    wire [0:0]  i_bid;
    wire [1:0]  i_bresp;
    wire        i_bvalid;
    wire        i_bready;
    wire [0:0]  i_arid;
    wire [31:0] i_araddr;
    wire [3:0]  i_arlen;
    wire [2:0]  i_arsize;
    wire [1:0]  i_arburst;
    wire [2:0]  i_arprot;
    wire        i_arvalid;
    wire        i_arready;
    wire [0:0]  i_rid;
    wire [31:0] i_rdata;
    wire [1:0]  i_rresp;
    wire        i_rlast;
    wire        i_rvalid;
    wire        i_rready;

    wire [0:0]  d_awid;
    wire [31:0] d_awaddr;
    wire [3:0]  d_awlen;
    wire [2:0]  d_awsize;
    wire [1:0]  d_awburst;
    wire [2:0]  d_awprot;
    wire        d_awvalid;
    wire        d_awready;
    wire [31:0] d_wdata;
    wire [3:0]  d_wstrb;
    wire        d_wlast;
    wire        d_wvalid;
    wire        d_wready;
    wire [0:0]  d_bid;
    wire [1:0]  d_bresp;
    wire        d_bvalid;
    wire        d_bready;
    wire [0:0]  d_arid;
    wire [31:0] d_araddr;
    wire [3:0]  d_arlen;
    wire [2:0]  d_arsize;
    wire [1:0]  d_arburst;
    wire [2:0]  d_arprot;
    wire        d_arvalid;
    wire        d_arready;
    wire [0:0]  d_rid;
    wire [31:0] d_rdata;
    wire [1:0]  d_rresp;
    wire        d_rlast;
    wire        d_rvalid;
    wire        d_rready;

    wire        apb_psel;
    wire        apb_penable;
    wire        apb_pwrite;
    wire [31:0] apb_paddr;
    wire [31:0] apb_pwdata;
    wire [3:0]  apb_pstrb;
    wire        apb_pready;
    wire [31:0] apb_prdata;
    wire        apb_pslverr;

    wire        spi_io_out_0;
    wire        spi_io_out_1;
    wire        spi_io_out_2;
    wire        spi_io_out_3;
    wire [3:0]  spi_io_oe;
    wire [3:0]  spi_io_in;

    wire        dap_ap_busy;
    wire        trace_valid;
    wire [2:0]  trace_kind;
    wire [31:0] trace_pc;
    wire [31:0] trace_address;
    wire [31:0] trace_data;
    wire [8:0]  trace_exception;
    wire        sleep;
    wire        lockup;
    wire        fault;
    wire        core_halted;
    wire [31:0] program_counter;
    wire        debug_instr_req;
    wire        debug_instr_ready;
    wire        debug_instr_error;
    wire        instr_cacheable;
    wire        data_cacheable;
    wire        data_bufferable;
    wire        data_shareable;
    wire [31:0] gpio_pad;

    // M19 supplies 40 MHz. The SoC currently closes timing at 20 MHz, so use
    // a fabric divider and route the divided clock through a global buffer.
    reg clk_div2_q = 1'b0;
    always @(posedge clk)
        clk_div2_q <= ~clk_div2_q;

    wire clk_sys;
    BUFG sys_clock_buffer (
        .I(clk_div2_q),
        .O(clk_sys)
    );

    // The board does not expose a dedicated logic reset pin. Configuration
    // initializes this counter to zero and releases the SoC after eight clocks.
    (* ASYNC_REG = "TRUE" *) reg [7:0] reset_release_q = 8'h00;
    always @(posedge clk_sys) begin
        if (!(&reset_release_q))
            reset_release_q <= {reset_release_q[6:0], 1'b1};
    end
    assign sys_reset_n = &reset_release_q;

    assign irq = {13'b0, gpio_irq, qspi_irq, uart_irq};
    assign spi_io_in = spi_io;
    assign spi_io[0] = spi_io_oe[0] ? spi_io_out_0 : 1'bz;
    assign spi_io[1] = spi_io_oe[1] ? spi_io_out_1 : 1'bz;
    assign spi_io[2] = spi_io_oe[2] ? spi_io_out_2 : 1'bz;
    assign spi_io[3] = spi_io_oe[3] ? spi_io_out_3 : 1'bz;

    // No external APB fallback is connected. Returning an error prevents a
    // software access to an unmapped address from hanging indefinitely.
    assign apb_pready  = 1'b1;
    assign apb_prdata  = 32'b0;
    assign apb_pslverr = apb_psel && apb_penable;

    assign gpio_pad = 32'bz;
    assign debug = program_counter[7:0];

    cortex_m3_soc #(
        .ENABLE_MPU(1'b0),
        .ENABLE_DEBUG(1'b1),
        .ENABLE_CACHES(1'b1)
    ) soc (
        .clk(clk_sys),
        .reset_n(sys_reset_n),
        .irq(irq),
        .event_in(|irq),

        .m_axi_i_awid(i_awid),
        .m_axi_i_awaddr(i_awaddr),
        .m_axi_i_awlen(i_awlen),
        .m_axi_i_awsize(i_awsize),
        .m_axi_i_awburst(i_awburst),
        .m_axi_i_awprot(i_awprot),
        .m_axi_i_awvalid(i_awvalid),
        .m_axi_i_awready(i_awready),
        .m_axi_i_wdata(i_wdata),
        .m_axi_i_wstrb(i_wstrb),
        .m_axi_i_wlast(i_wlast),
        .m_axi_i_wvalid(i_wvalid),
        .m_axi_i_wready(i_wready),
        .m_axi_i_bid(i_bid),
        .m_axi_i_bresp(i_bresp),
        .m_axi_i_bvalid(i_bvalid),
        .m_axi_i_bready(i_bready),
        .m_axi_i_arid(i_arid),
        .m_axi_i_araddr(i_araddr),
        .m_axi_i_arlen(i_arlen),
        .m_axi_i_arsize(i_arsize),
        .m_axi_i_arburst(i_arburst),
        .m_axi_i_arprot(i_arprot),
        .m_axi_i_arvalid(i_arvalid),
        .m_axi_i_arready(i_arready),
        .m_axi_i_rid(i_rid),
        .m_axi_i_rdata(i_rdata),
        .m_axi_i_rresp(i_rresp),
        .m_axi_i_rlast(i_rlast),
        .m_axi_i_rvalid(i_rvalid),
        .m_axi_i_rready(i_rready),

        .m_axi_d_awid(d_awid),
        .m_axi_d_awaddr(d_awaddr),
        .m_axi_d_awlen(d_awlen),
        .m_axi_d_awsize(d_awsize),
        .m_axi_d_awburst(d_awburst),
        .m_axi_d_awprot(d_awprot),
        .m_axi_d_awvalid(d_awvalid),
        .m_axi_d_awready(d_awready),
        .m_axi_d_wdata(d_wdata),
        .m_axi_d_wstrb(d_wstrb),
        .m_axi_d_wlast(d_wlast),
        .m_axi_d_wvalid(d_wvalid),
        .m_axi_d_wready(d_wready),
        .m_axi_d_bid(d_bid),
        .m_axi_d_bresp(d_bresp),
        .m_axi_d_bvalid(d_bvalid),
        .m_axi_d_bready(d_bready),
        .m_axi_d_arid(d_arid),
        .m_axi_d_araddr(d_araddr),
        .m_axi_d_arlen(d_arlen),
        .m_axi_d_arsize(d_arsize),
        .m_axi_d_arburst(d_arburst),
        .m_axi_d_arprot(d_arprot),
        .m_axi_d_arvalid(d_arvalid),
        .m_axi_d_arready(d_arready),
        .m_axi_d_rid(d_rid),
        .m_axi_d_rdata(d_rdata),
        .m_axi_d_rresp(d_rresp),
        .m_axi_d_rlast(d_rlast),
        .m_axi_d_rvalid(d_rvalid),
        .m_axi_d_rready(d_rready),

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
        .qspi_io_out({spi_io_out_3, spi_io_out_2,
                      spi_io_out_1, spi_io_out_0}),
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
        .dbg_pready(),
        .dbg_prdata(),
        .dbg_pslverr(),

        .swclk(swclk),
        .swdio(swdio),
        .tck(1'b0),
        .tms(1'b0),
        .tdi(1'b0),
        .tdo(),
        .dap_ap_busy(dap_ap_busy),

        .trace_ready(1'b1),
        .trace_valid(trace_valid),
        .trace_kind(trace_kind),
        .trace_pc(trace_pc),
        .trace_address(trace_address),
        .trace_data(trace_data),
        .trace_exception(trace_exception),

        .sleep(sleep),
        .lockup(lockup),
        .fault(fault),
        .core_halted(core_halted),
        .program_counter(program_counter),
        .debug_instr_req(debug_instr_req),
        .debug_instr_ready(debug_instr_ready),
        .debug_instr_error(debug_instr_error),
        .instr_cacheable(instr_cacheable),
        .data_cacheable(data_cacheable),
        .data_bufferable(data_bufferable),
        .data_shareable(data_shareable)
    );

    m3_axi_dual_port_ram #(
        // Vivado launches project synthesis from z7020.runs/synth_1.
        .FIRMWARE_HEX("../../src/firmware.mem"),
        .RAM_BYTES(32768)
    ) memory (
        .clk(clk_sys),
        .reset_n(sys_reset_n),

        .i_s_awid(i_awid),
        .i_s_awaddr(i_awaddr),
        .i_s_awlen(i_awlen),
        .i_s_awsize(i_awsize),
        .i_s_awburst(i_awburst),
        .i_s_awprot(i_awprot),
        .i_s_awvalid(i_awvalid),
        .i_s_awready(i_awready),
        .i_s_wdata(i_wdata),
        .i_s_wstrb(i_wstrb),
        .i_s_wlast(i_wlast),
        .i_s_wvalid(i_wvalid),
        .i_s_wready(i_wready),
        .i_s_bid(i_bid),
        .i_s_bresp(i_bresp),
        .i_s_bvalid(i_bvalid),
        .i_s_bready(i_bready),
        .i_s_arid(i_arid),
        .i_s_araddr(i_araddr),
        .i_s_arlen(i_arlen),
        .i_s_arsize(i_arsize),
        .i_s_arburst(i_arburst),
        .i_s_arprot(i_arprot),
        .i_s_arvalid(i_arvalid),
        .i_s_arready(i_arready),
        .i_s_rid(i_rid),
        .i_s_rdata(i_rdata),
        .i_s_rresp(i_rresp),
        .i_s_rlast(i_rlast),
        .i_s_rvalid(i_rvalid),
        .i_s_rready(i_rready),

        .d_s_awid(d_awid),
        .d_s_awaddr(d_awaddr),
        .d_s_awlen(d_awlen),
        .d_s_awsize(d_awsize),
        .d_s_awburst(d_awburst),
        .d_s_awprot(d_awprot),
        .d_s_awvalid(d_awvalid),
        .d_s_awready(d_awready),
        .d_s_wdata(d_wdata),
        .d_s_wstrb(d_wstrb),
        .d_s_wlast(d_wlast),
        .d_s_wvalid(d_wvalid),
        .d_s_wready(d_wready),
        .d_s_bid(d_bid),
        .d_s_bresp(d_bresp),
        .d_s_bvalid(d_bvalid),
        .d_s_bready(d_bready),
        .d_s_arid(d_arid),
        .d_s_araddr(d_araddr),
        .d_s_arlen(d_arlen),
        .d_s_arsize(d_arsize),
        .d_s_arburst(d_arburst),
        .d_s_arprot(d_arprot),
        .d_s_arvalid(d_arvalid),
        .d_s_arready(d_arready),
        .d_s_rid(d_rid),
        .d_s_rdata(d_rdata),
        .d_s_rresp(d_rresp),
        .d_s_rlast(d_rlast),
        .d_s_rvalid(d_rvalid),
        .d_s_rready(d_rready)
    );
endmodule

