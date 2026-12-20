`timescale 1ns/1ps

// AHB-only M3E-4 SoC integration.
//
// cortex_m3_soc retains both the AHB-Lite and AXI4 profiles so the optional
// AXI RTL and tests remain usable. Board and AHB integration code uses this
// facade instead, which selects AHB-Lite and exposes no AXI bus ports.
module cortex_m3_soc_ahb #(
    parameter ENABLE_MPU = 1,
    parameter ENABLE_DEBUG = 1,
    parameter ENABLE_TRACE = 1,
    parameter ENABLE_CACHES = 1,
    parameter ENABLE_DCACHE = ENABLE_CACHES,
    parameter ENABLE_QSPI_FLASH = 0,
    parameter integer FLASH_CLOCK_DIV = 2,
    parameter CACHE_FLASH_ONLY = 0
) (
    input  wire        clk,
    input  wire        reset_n,

    input  wire [15:0] irq,
    input  wire        event_in,

    // Instruction AHB-Lite master.
    output wire [31:0] m_ahb_i_haddr,
    output wire [2:0]  m_ahb_i_hburst,
    output wire [2:0]  m_ahb_i_hsize,
    output wire [1:0]  m_ahb_i_htrans,
    output wire        m_ahb_i_hwrite,
    output wire [3:0]  m_ahb_i_hprot,
    output wire [31:0] m_ahb_i_hwdata,
    output wire [3:0]  m_ahb_i_hstrb,
    input  wire        m_ahb_i_hready,
    input  wire        m_ahb_i_hresp,
    input  wire [31:0] m_ahb_i_hrdata,

    // Data AHB-Lite master.
    output wire [31:0] m_ahb_d_haddr,
    output wire [2:0]  m_ahb_d_hburst,
    output wire [2:0]  m_ahb_d_hsize,
    output wire [1:0]  m_ahb_d_htrans,
    output wire        m_ahb_d_hwrite,
    output wire [3:0]  m_ahb_d_hprot,
    output wire [31:0] m_ahb_d_hwdata,
    output wire [3:0]  m_ahb_d_hstrb,
    input  wire        m_ahb_d_hready,
    input  wire        m_ahb_d_hresp,
    input  wire [31:0] m_ahb_d_hrdata,

    // External APB master.
    output wire        m_apb_psel,
    output wire        m_apb_penable,
    output wire        m_apb_pwrite,
    output wire [31:0] m_apb_paddr,
    output wire [31:0] m_apb_pwdata,
    output wire [3:0]  m_apb_pstrb,
    input  wire        m_apb_pready,
    input  wire [31:0] m_apb_prdata,
    input  wire        m_apb_pslverr,

    // Integrated UART (APB).
    output wire        uart_txd,
    input  wire        uart_rxd,
    output wire        uart_irq,

    // Integrated QSPI controller (data AHB).
    output wire        qspi_sclk,
    output wire        qspi_cs_n,
    output wire [3:0]  qspi_io_out,
    output wire [3:0]  qspi_io_oe,
    input  wire [3:0]  qspi_io_in,
    output wire        qspi_irq,

    // Integrated 32-bit GPIO (data AHB).
    inout  wire [31:0] gpio_pad,
    output wire        gpio_irq,

    // Debugger APB slave.
    input  wire        dbg_psel,
    input  wire        dbg_penable,
    input  wire        dbg_pwrite,
    input  wire [31:0] dbg_paddr,
    input  wire [31:0] dbg_pwdata,
    input  wire [3:0]  dbg_pstrb,
    output wire        dbg_pready,
    output wire [31:0] dbg_prdata,
    output wire        dbg_pslverr,

    // Physical SWD/JTAG debug transport.
    input  wire        swclk,
    inout  wire        swdio,
    input  wire        tck,
    input  wire        tms,
    input  wire        tdi,
    output wire        tdo,
    output wire        dap_ap_busy,
    output wire [7:0]  dap_debug_state,

    // Compact trace stream.
    input  wire        trace_ready,
    output wire        trace_valid,
    output wire [2:0]  trace_kind,
    output wire [31:0] trace_pc,
    output wire [31:0] trace_address,
    output wire [31:0] trace_data,
    output wire [8:0]  trace_exception,

    output wire        sleep,
    output wire        lockup,
    output wire        fault,
    output wire        core_halted,
    output wire [31:0] program_counter,
    output wire        debug_instr_req,
    output wire        debug_instr_ready,
    output wire        debug_instr_error,
    output wire        instr_cacheable,
    output wire        data_cacheable,
    output wire        data_bufferable,
    output wire        data_shareable
);
    cortex_m3_soc #(
        .ENABLE_MPU(ENABLE_MPU),
        .ENABLE_DEBUG(ENABLE_DEBUG),
        .ENABLE_TRACE(ENABLE_TRACE),
        .ENABLE_CACHES(ENABLE_CACHES),
        .ENABLE_DCACHE(ENABLE_DCACHE),
        .USE_AHB(1'b1),
        .ENABLE_QSPI_FLASH(ENABLE_QSPI_FLASH),
        .FLASH_CLOCK_DIV(FLASH_CLOCK_DIV),
        .CACHE_FLASH_ONLY(CACHE_FLASH_ONLY)
    ) soc (
        .clk(clk),
        .reset_n(reset_n),
        .irq(irq),
        .event_in(event_in),

        // AXI is disabled by USE_AHB. Tie its inputs low and leave its
        // inactive outputs unconnected; they are not part of this integration.
        .m_axi_i_awready(1'b0),
        .m_axi_i_wready(1'b0),
        .m_axi_i_bid(1'b0),
        .m_axi_i_bresp(2'b0),
        .m_axi_i_bvalid(1'b0),
        .m_axi_i_arready(1'b0),
        .m_axi_i_rid(1'b0),
        .m_axi_i_rdata(32'b0),
        .m_axi_i_rresp(2'b0),
        .m_axi_i_rlast(1'b0),
        .m_axi_i_rvalid(1'b0),
        .m_axi_d_awready(1'b0),
        .m_axi_d_wready(1'b0),
        .m_axi_d_bid(1'b0),
        .m_axi_d_bresp(2'b0),
        .m_axi_d_bvalid(1'b0),
        .m_axi_d_arready(1'b0),
        .m_axi_d_rid(1'b0),
        .m_axi_d_rdata(32'b0),
        .m_axi_d_rresp(2'b0),
        .m_axi_d_rlast(1'b0),
        .m_axi_d_rvalid(1'b0),

        .m_ahb_i_haddr(m_ahb_i_haddr),
        .m_ahb_i_hburst(m_ahb_i_hburst),
        .m_ahb_i_hsize(m_ahb_i_hsize),
        .m_ahb_i_htrans(m_ahb_i_htrans),
        .m_ahb_i_hwrite(m_ahb_i_hwrite),
        .m_ahb_i_hprot(m_ahb_i_hprot),
        .m_ahb_i_hwdata(m_ahb_i_hwdata),
        .m_ahb_i_hstrb(m_ahb_i_hstrb),
        .m_ahb_i_hready(m_ahb_i_hready),
        .m_ahb_i_hresp(m_ahb_i_hresp),
        .m_ahb_i_hrdata(m_ahb_i_hrdata),

        .m_ahb_d_haddr(m_ahb_d_haddr),
        .m_ahb_d_hburst(m_ahb_d_hburst),
        .m_ahb_d_hsize(m_ahb_d_hsize),
        .m_ahb_d_htrans(m_ahb_d_htrans),
        .m_ahb_d_hwrite(m_ahb_d_hwrite),
        .m_ahb_d_hprot(m_ahb_d_hprot),
        .m_ahb_d_hwdata(m_ahb_d_hwdata),
        .m_ahb_d_hstrb(m_ahb_d_hstrb),
        .m_ahb_d_hready(m_ahb_d_hready),
        .m_ahb_d_hresp(m_ahb_d_hresp),
        .m_ahb_d_hrdata(m_ahb_d_hrdata),

        .m_apb_psel(m_apb_psel),
        .m_apb_penable(m_apb_penable),
        .m_apb_pwrite(m_apb_pwrite),
        .m_apb_paddr(m_apb_paddr),
        .m_apb_pwdata(m_apb_pwdata),
        .m_apb_pstrb(m_apb_pstrb),
        .m_apb_pready(m_apb_pready),
        .m_apb_prdata(m_apb_prdata),
        .m_apb_pslverr(m_apb_pslverr),

        .uart_txd(uart_txd),
        .uart_rxd(uart_rxd),
        .uart_irq(uart_irq),

        .qspi_sclk(qspi_sclk),
        .qspi_cs_n(qspi_cs_n),
        .qspi_io_out(qspi_io_out),
        .qspi_io_oe(qspi_io_oe),
        .qspi_io_in(qspi_io_in),
        .qspi_irq(qspi_irq),

        .gpio_pad(gpio_pad),
        .gpio_irq(gpio_irq),

        .dbg_psel(dbg_psel),
        .dbg_penable(dbg_penable),
        .dbg_pwrite(dbg_pwrite),
        .dbg_paddr(dbg_paddr),
        .dbg_pwdata(dbg_pwdata),
        .dbg_pstrb(dbg_pstrb),
        .dbg_pready(dbg_pready),
        .dbg_prdata(dbg_prdata),
        .dbg_pslverr(dbg_pslverr),

        .swclk(swclk),
        .swdio(swdio),
        .tck(tck),
        .tms(tms),
        .tdi(tdi),
        .tdo(tdo),
        .dap_ap_busy(dap_ap_busy),
        .dap_debug_state(dap_debug_state),

        .trace_ready(trace_ready),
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
endmodule
