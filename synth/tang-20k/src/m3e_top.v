`timescale 1ns/1ps

// Tang Prime / GW2A-18C board top for the M3E-4 SoC.
// Pin locations are intentionally omitted so board constraints can be
// supplied independently in a .cst file.
module m3e_top #(
    parameter integer RAM_BYTES = 32768,
    parameter integer DAP_UART_MONITOR = 0
) (
    input  wire        clk,
    input  wire        reset_n,

    output wire        uart_txd,
    input  wire        uart_rxd,

    output wire        qspi_sclk,
    output wire        qspi_cs_n,
    inout  wire [3:0]  qspi_io,

    inout  wire [31:0] gpio,

    output wire [7:0]  debug,

    input  wire        swclk,
    inout  wire        swdio,

    output wire [3:0]  status_led
);
    wire        sys_reset_n;
    wire [15:0] irq;
    wire        uart_irq;
    wire        qspi_irq;
    wire        gpio_irq;

    wire [31:0] i_haddr;
    wire [2:0]  i_hburst;
    wire [2:0]  i_hsize;
    wire [1:0]  i_htrans;
    wire        i_hwrite;
    wire [3:0]  i_hprot;
    wire [31:0] i_hwdata;
    wire [3:0]  i_hstrb;
    wire        i_hready;
    wire        i_hreadyout;
    wire        i_hresp;
    wire [31:0] i_hrdata;

    wire [31:0] d_haddr;
    wire [2:0]  d_hburst;
    wire [2:0]  d_hsize;
    wire [1:0]  d_htrans;
    wire        d_hwrite;
    wire [3:0]  d_hprot;
    wire [31:0] d_hwdata;
    wire [3:0]  d_hstrb;
    wire        d_hready;
    wire        d_hreadyout;
    wire        d_hresp;
    wire [31:0] d_hrdata;

    wire        apb_psel;
    wire        apb_penable;
    wire        apb_pwrite;
    wire [31:0] apb_paddr;
    wire [31:0] apb_pwdata;
    wire [3:0]  apb_pstrb;
    wire        apb_pready;
    wire [31:0] apb_prdata;
    wire        apb_pslverr;

    wire        qspi_io_out_0;
    wire        qspi_io_out_1;
    wire        qspi_io_out_2;
    wire        qspi_io_out_3;
    wire [3:0]  qspi_io_oe;
    wire [3:0]  qspi_io_in;
    wire        clk_sys;
    wire        soc_uart_txd;
    wire        monitor_uart_txd;

    wire        dap_ap_busy;
    wire [7:0]  dap_debug_state;
    wire        trace_valid;
    wire [2:0]  trace_kind;
    wire [31:0] trace_pc;
    wire [31:0] trace_address;
    wire [31:0] trace_data;
    wire [8:0]  trace_exception;

    wire [0:0]  unused_axi_i_awid;
    wire [31:0] unused_axi_i_awaddr;
    wire [3:0]  unused_axi_i_awlen;
    wire [2:0]  unused_axi_i_awsize;
    wire [1:0]  unused_axi_i_awburst;
    wire [2:0]  unused_axi_i_awprot;
    wire        unused_axi_i_awvalid;
    wire [31:0] unused_axi_i_wdata;
    wire [3:0]  unused_axi_i_wstrb;
    wire        unused_axi_i_wlast;
    wire        unused_axi_i_wvalid;
    wire        unused_axi_i_bready;
    wire [0:0]  unused_axi_i_arid;
    wire [31:0] unused_axi_i_araddr;
    wire [3:0]  unused_axi_i_arlen;
    wire [2:0]  unused_axi_i_arsize;
    wire [1:0]  unused_axi_i_arburst;
    wire [2:0]  unused_axi_i_arprot;
    wire        unused_axi_i_arvalid;
    wire        unused_axi_i_rready;

    wire [0:0]  unused_axi_d_awid;
    wire [31:0] unused_axi_d_awaddr;
    wire [3:0]  unused_axi_d_awlen;
    wire [2:0]  unused_axi_d_awsize;
    wire [1:0]  unused_axi_d_awburst;
    wire [2:0]  unused_axi_d_awprot;
    wire        unused_axi_d_awvalid;
    wire [31:0] unused_axi_d_wdata;
    wire [3:0]  unused_axi_d_wstrb;
    wire        unused_axi_d_wlast;
    wire        unused_axi_d_wvalid;
    wire        unused_axi_d_bready;
    wire [0:0]  unused_axi_d_arid;
    wire [31:0] unused_axi_d_araddr;
    wire [3:0]  unused_axi_d_arlen;
    wire [2:0]  unused_axi_d_arsize;
    wire [1:0]  unused_axi_d_arburst;
    wire [2:0]  unused_axi_d_arprot;
    wire        unused_axi_d_arvalid;
    wire        unused_axi_d_rready;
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

    // The placed core does not meet 27 MHz, so run the SoC and memories from
    // the Tang clock resource divider at 13.5 MHz.
    CLKDIV sys_clock_divider (
        .HCLKIN(clk),
        .RESETN(reset_n),
        .CALIB(1'b0),
        .CLKOUT(clk_sys)
    );
    defparam sys_clock_divider.DIV_MODE = "2";

    reg [15:0] reset_release_q;
    always @(posedge clk_sys or negedge reset_n) begin
        if (!reset_n)
            reset_release_q <= 16'b0;
        else
            reset_release_q <= {reset_release_q[14:0], 1'b1};
    end
    assign sys_reset_n = reset_release_q[15];

    assign irq = {13'b0, gpio_irq, qspi_irq, uart_irq};
    assign qspi_io_in[0] = qspi_io[0];
    assign qspi_io_in[1] = qspi_io[1];
    assign qspi_io_in[2] = qspi_io[2];
    assign qspi_io_in[3] = qspi_io[3];
    assign qspi_io[0] = qspi_io_oe[0] ? qspi_io_out_0 : 1'bz;
    assign qspi_io[1] = qspi_io_oe[1] ? qspi_io_out_1 : 1'bz;
    assign qspi_io[2] = qspi_io_oe[2] ? qspi_io_out_2 : 1'bz;
    assign qspi_io[3] = qspi_io_oe[3] ? qspi_io_out_3 : 1'bz;

    // There is no external APB device on the board top. Terminate fallback
    // accesses with an error so the CPU can recover instead of hanging.
    assign apb_pready  = 1'b1;
    assign apb_prdata  = 32'b0;
    assign apb_pslverr = apb_psel && apb_penable;

    assign status_led = program_counter[3:0];
    // Permanent DAP diagnostic build. D1-D3=ACK[0:2],
    // D5-D7=SWD phase[2:0].
    assign debug = dap_debug_state;

    generate
        if (DAP_UART_MONITOR) begin : dap_uart_diag
            assign uart_txd = monitor_uart_txd;

            m3_dap_uart_monitor uart_monitor (
                .clk(clk_sys),
                .reset_n(sys_reset_n),
                .dap_state(dap_debug_state),
                .uart_txd(monitor_uart_txd)
            );
        end else begin : soc_uart
            assign uart_txd = soc_uart_txd;
            assign monitor_uart_txd = 1'b1;
        end
    endgenerate

    cortex_m3_soc #(
        .ENABLE_MPU(1'b0),
        .ENABLE_DEBUG(1'b1),
        .ENABLE_TRACE(1'b0),
        .ENABLE_CACHES(1'b1),
        .ENABLE_DCACHE(1'b0),
        .USE_AHB(1'b1),
        .ENABLE_QSPI_FLASH(1'b1),
        .FLASH_CLOCK_DIV(26)
    ) soc (
        .clk(clk_sys),
        .reset_n(sys_reset_n),
        .irq(irq),
        .event_in(|irq),

        .m_axi_i_awid(unused_axi_i_awid),
        .m_axi_i_awaddr(unused_axi_i_awaddr),
        .m_axi_i_awlen(unused_axi_i_awlen),
        .m_axi_i_awsize(unused_axi_i_awsize),
        .m_axi_i_awburst(unused_axi_i_awburst),
        .m_axi_i_awprot(unused_axi_i_awprot),
        .m_axi_i_awvalid(unused_axi_i_awvalid),
        .m_axi_i_awready(1'b0),
        .m_axi_i_wdata(unused_axi_i_wdata),
        .m_axi_i_wstrb(unused_axi_i_wstrb),
        .m_axi_i_wlast(unused_axi_i_wlast),
        .m_axi_i_wvalid(unused_axi_i_wvalid),
        .m_axi_i_wready(1'b0),
        .m_axi_i_bid(1'b0),
        .m_axi_i_bresp(2'b0),
        .m_axi_i_bvalid(1'b0),
        .m_axi_i_bready(unused_axi_i_bready),
        .m_axi_i_arid(unused_axi_i_arid),
        .m_axi_i_araddr(unused_axi_i_araddr),
        .m_axi_i_arlen(unused_axi_i_arlen),
        .m_axi_i_arsize(unused_axi_i_arsize),
        .m_axi_i_arburst(unused_axi_i_arburst),
        .m_axi_i_arprot(unused_axi_i_arprot),
        .m_axi_i_arvalid(unused_axi_i_arvalid),
        .m_axi_i_arready(1'b0),
        .m_axi_i_rid(1'b0),
        .m_axi_i_rdata(32'b0),
        .m_axi_i_rresp(2'b0),
        .m_axi_i_rlast(1'b0),
        .m_axi_i_rvalid(1'b0),
        .m_axi_i_rready(unused_axi_i_rready),

        .m_axi_d_awid(unused_axi_d_awid),
        .m_axi_d_awaddr(unused_axi_d_awaddr),
        .m_axi_d_awlen(unused_axi_d_awlen),
        .m_axi_d_awsize(unused_axi_d_awsize),
        .m_axi_d_awburst(unused_axi_d_awburst),
        .m_axi_d_awprot(unused_axi_d_awprot),
        .m_axi_d_awvalid(unused_axi_d_awvalid),
        .m_axi_d_awready(1'b0),
        .m_axi_d_wdata(unused_axi_d_wdata),
        .m_axi_d_wstrb(unused_axi_d_wstrb),
        .m_axi_d_wlast(unused_axi_d_wlast),
        .m_axi_d_wvalid(unused_axi_d_wvalid),
        .m_axi_d_wready(1'b0),
        .m_axi_d_bid(1'b0),
        .m_axi_d_bresp(2'b0),
        .m_axi_d_bvalid(1'b0),
        .m_axi_d_bready(unused_axi_d_bready),
        .m_axi_d_arid(unused_axi_d_arid),
        .m_axi_d_araddr(unused_axi_d_araddr),
        .m_axi_d_arlen(unused_axi_d_arlen),
        .m_axi_d_arsize(unused_axi_d_arsize),
        .m_axi_d_arburst(unused_axi_d_arburst),
        .m_axi_d_arprot(unused_axi_d_arprot),
        .m_axi_d_arvalid(unused_axi_d_arvalid),
        .m_axi_d_arready(1'b0),
        .m_axi_d_rid(1'b0),
        .m_axi_d_rdata(32'b0),
        .m_axi_d_rresp(2'b0),
        .m_axi_d_rlast(1'b0),
        .m_axi_d_rvalid(1'b0),
        .m_axi_d_rready(unused_axi_d_rready),

        .m_ahb_i_haddr(i_haddr),
        .m_ahb_i_hburst(i_hburst),
        .m_ahb_i_hsize(i_hsize),
        .m_ahb_i_htrans(i_htrans),
        .m_ahb_i_hwrite(i_hwrite),
        .m_ahb_i_hprot(i_hprot),
        .m_ahb_i_hwdata(i_hwdata),
        .m_ahb_i_hstrb(i_hstrb),
        .m_ahb_i_hready(i_hready),
        .m_ahb_i_hresp(i_hresp),
        .m_ahb_i_hrdata(i_hrdata),

        .m_ahb_d_haddr(d_haddr),
        .m_ahb_d_hburst(d_hburst),
        .m_ahb_d_hsize(d_hsize),
        .m_ahb_d_htrans(d_htrans),
        .m_ahb_d_hwrite(d_hwrite),
        .m_ahb_d_hprot(d_hprot),
        .m_ahb_d_hwdata(d_hwdata),
        .m_ahb_d_hstrb(d_hstrb),
        .m_ahb_d_hready(d_hready),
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

        .uart_txd(soc_uart_txd),
        .uart_rxd(uart_rxd),
        .uart_irq(uart_irq),

        .qspi_sclk(qspi_sclk),
        .qspi_cs_n(qspi_cs_n),
        .qspi_io_out({qspi_io_out_3, qspi_io_out_2,
                      qspi_io_out_1, qspi_io_out_0}),
        .qspi_io_oe(qspi_io_oe),
        .qspi_io_in(qspi_io_in),
        .qspi_irq(qspi_irq),

        .gpio_pad(gpio),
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
        .dap_debug_state(dap_debug_state),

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

    m3_ahb_lite_dual_port_ram #(
        .FIRMWARE_HEX("src/firmware.hex"),
        .RAM_BYTES(RAM_BYTES)
    ) memory (
        .clk(clk_sys),
        .reset_n(sys_reset_n),

        .i_s_ahb_haddr(i_haddr),
        .i_s_ahb_hsize(i_hsize),
        .i_s_ahb_htrans(i_htrans),
        .i_s_ahb_hwrite(i_hwrite),
        .i_s_ahb_hprot(i_hprot),
        .i_s_ahb_hwdata(i_hwdata),
        .i_s_ahb_hstrb(i_hstrb),
        .i_s_ahb_hready(i_hready),
        .i_s_ahb_hreadyout(i_hreadyout),
        .i_s_ahb_hresp(i_hresp),
        .i_s_ahb_hrdata(i_hrdata),

        .d_s_ahb_haddr(d_haddr),
        .d_s_ahb_hsize(d_hsize),
        .d_s_ahb_htrans(d_htrans),
        .d_s_ahb_hwrite(d_hwrite),
        .d_s_ahb_hprot(d_hprot),
        .d_s_ahb_hwdata(d_hwdata),
        .d_s_ahb_hstrb(d_hstrb),
        .d_s_ahb_hready(d_hready),
        .d_s_ahb_hreadyout(d_hreadyout),
        .d_s_ahb_hresp(d_hresp),
        .d_s_ahb_hrdata(d_hrdata)
    );

    assign i_hready = i_hreadyout;
    assign d_hready = d_hreadyout;
endmodule
