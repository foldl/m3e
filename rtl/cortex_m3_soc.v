`timescale 1ns/1ps

// M3E-4 educational Cortex-M3 SoC integration.
//
// The core retains its simple request/ready ports. This wrapper adds:
// - selectable AHB-Lite or full AXI4 burst masters for the two memory paths;
// - associative write-back/write-through data caching with 16-byte lines;
// - an APB burst adapter with an internal FIFO UART;
// - internal AXI QSPI and GPIO peripherals; and
// - ordered self-modifying-code maintenance and an APB debugger port.
module cortex_m3_soc #(
    parameter ENABLE_MPU = 1,
    parameter ENABLE_DEBUG = 1,
    parameter ENABLE_TRACE = 1,
    parameter ENABLE_CACHES = 1,
    parameter ENABLE_DCACHE = ENABLE_CACHES,
    parameter USE_AHB = 0,
    parameter ENABLE_QSPI_FLASH = 0,
    parameter integer FLASH_CLOCK_DIV = 2,
    // Restrict instruction caching to the flash XIP window. Boot RAM and
    // ordinary system RAM remain directly executable but bypass I-cache, so
    // debugger writes there are immediately visible without invalidation.
    parameter CACHE_FLASH_ONLY = 0
) (
    input  wire        clk,
    input  wire        reset_n,

    input  wire [15:0] irq,
    input  wire        event_in,

    // Instruction AXI4 master.
    output wire [0:0]  m_axi_i_awid,
    output wire [31:0] m_axi_i_awaddr,
    output wire [3:0]  m_axi_i_awlen,
    output wire [2:0]  m_axi_i_awsize,
    output wire [1:0]  m_axi_i_awburst,
    output wire [2:0]  m_axi_i_awprot,
    output wire        m_axi_i_awvalid,
    input  wire        m_axi_i_awready,
    output wire [31:0] m_axi_i_wdata,
    output wire [3:0]  m_axi_i_wstrb,
    output wire        m_axi_i_wlast,
    output wire        m_axi_i_wvalid,
    input  wire        m_axi_i_wready,
    input  wire [0:0]  m_axi_i_bid,
    input  wire [1:0]  m_axi_i_bresp,
    input  wire        m_axi_i_bvalid,
    output wire        m_axi_i_bready,
    output wire [0:0]  m_axi_i_arid,
    output wire [31:0] m_axi_i_araddr,
    output wire [3:0]  m_axi_i_arlen,
    output wire [2:0]  m_axi_i_arsize,
    output wire [1:0]  m_axi_i_arburst,
    output wire [2:0]  m_axi_i_arprot,
    output wire        m_axi_i_arvalid,
    input  wire        m_axi_i_arready,
    input  wire [0:0]  m_axi_i_rid,
    input  wire [31:0] m_axi_i_rdata,
    input  wire [1:0]  m_axi_i_rresp,
    input  wire        m_axi_i_rlast,
    input  wire        m_axi_i_rvalid,
    output wire        m_axi_i_rready,

    // Data AXI4 master.
    output wire [0:0]  m_axi_d_awid,
    output wire [31:0] m_axi_d_awaddr,
    output wire [3:0]  m_axi_d_awlen,
    output wire [2:0]  m_axi_d_awsize,
    output wire [1:0]  m_axi_d_awburst,
    output wire [2:0]  m_axi_d_awprot,
    output wire        m_axi_d_awvalid,
    input  wire        m_axi_d_awready,
    output wire [31:0] m_axi_d_wdata,
    output wire [3:0]  m_axi_d_wstrb,
    output wire        m_axi_d_wlast,
    output wire        m_axi_d_wvalid,
    input  wire        m_axi_d_wready,
    input  wire [0:0]  m_axi_d_bid,
    input  wire [1:0]  m_axi_d_bresp,
    input  wire        m_axi_d_bvalid,
    output wire        m_axi_d_bready,
    output wire [0:0]  m_axi_d_arid,
    output wire [31:0] m_axi_d_araddr,
    output wire [3:0]  m_axi_d_arlen,
    output wire [2:0]  m_axi_d_arsize,
    output wire [1:0]  m_axi_d_arburst,
    output wire [2:0]  m_axi_d_arprot,
    output wire        m_axi_d_arvalid,
    input  wire        m_axi_d_arready,
    input  wire [0:0]  m_axi_d_rid,
    input  wire [31:0] m_axi_d_rdata,
    input  wire [1:0]  m_axi_d_rresp,
    input  wire        m_axi_d_rlast,
    input  wire        m_axi_d_rvalid,
    output wire        m_axi_d_rready,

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

    // Integrated QSPI controller (data AXI).
    output wire        qspi_sclk,
    output wire        qspi_cs_n,
    output wire [3:0]  qspi_io_out,
    output wire [3:0]  qspi_io_oe,
    input  wire [3:0]  qspi_io_in,
    output wire        qspi_irq,

    // Integrated 32-bit GPIO (data AXI).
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
`include "m3_cache_encoding.vh"

    localparam [19:0] QSPI_ADDRESS_PAGE = 20'h40000;
    localparam [19:0] GPIO_ADDRESS_PAGE = 20'h40001;
    localparam [19:0] UART_ADDRESS_PAGE = 20'hE0041;
    localparam [31:0] FLASH_BASE = 32'h0001_0000;
    localparam [31:0] FLASH_END  = 32'h0081_0000;

    wire        core_instr_req;
    wire [31:0] core_instr_addr;
    wire [31:0] core_instr_rdata;
    wire        core_instr_ready;
    wire        core_instr_error;
    assign debug_instr_req = core_instr_req;
    assign debug_instr_ready = core_instr_ready;
    assign debug_instr_error = core_instr_error;

    wire        core_data_req;
    wire        core_data_we;
    wire [31:0] core_data_addr;
    wire [31:0] core_data_wdata;
    wire [3:0]  core_data_wstrb;
    wire [31:0] core_data_rdata;
    wire        core_data_ready;
    wire        core_data_error;

    wire        core_icache_enable;
    wire        core_dcache_enable;
    wire        core_processor_reset;
    wire        core_instr_cacheable;
    wire        core_reg_ready;
    wire [31:0] core_reg_read_data;
    wire        core_retired;

    wire        debug_halt_request;
    wire        debug_resume_request;
    wire        debug_step_request;
    wire        debug_reg_access_valid;
    wire        debug_reg_access_write;
    wire [6:0]  debug_reg_selector;
    wire [31:0] debug_reg_write_data;
    wire        debug_enable;
    wire        debug_trace_enable;
    wire [10:0] debug_vector_catch;
    wire        core_debug_event_valid;

    wire        dap_apb_psel;
    wire        dap_apb_penable;
    wire        dap_apb_pwrite;
    wire [31:0] dap_apb_paddr;
    wire [31:0] dap_apb_pwdata;
    wire [3:0]  dap_apb_pstrb;
    wire        dap_apb_pready;
    wire [31:0] dap_apb_prdata;
    wire        dap_apb_pslverr;

    wire dap_debug_psel =
        dap_apb_psel && (dap_apb_paddr[31:20] == 12'hE00);
    wire dap_system_psel = dap_apb_psel && !dap_debug_psel;
    wire dap_system_pready;
    wire [31:0] dap_system_prdata;
    wire dap_system_pslverr;
    wire [31:0] debug_ahb_haddr;
    wire [2:0]  debug_ahb_hburst;
    wire [2:0]  debug_ahb_hsize;
    wire [1:0]  debug_ahb_htrans;
    wire        debug_ahb_hwrite;
    wire [3:0]  debug_ahb_hprot;
    wire [31:0] debug_ahb_hwdata;
    wire [3:0]  debug_ahb_hstrb;
    wire        debug_ahb_data_phase;
    wire        debug_ahb_hready;
    wire        debug_ahb_hresp;
    wire [31:0] debug_ahb_hrdata;

    wire        dap_owns_debug_apb = dap_debug_psel;
    wire        debug_apb_psel =
        dap_owns_debug_apb ? dap_debug_psel : dbg_psel;
    wire        debug_apb_penable =
        dap_owns_debug_apb ? dap_apb_penable : dbg_penable;
    wire        debug_apb_pwrite =
        dap_owns_debug_apb ? dap_apb_pwrite : dbg_pwrite;
    wire [31:0] debug_apb_paddr =
        dap_owns_debug_apb ? dap_apb_paddr : dbg_paddr;
    wire [31:0] debug_apb_pwdata =
        dap_owns_debug_apb ? dap_apb_pwdata : dbg_pwdata;
    wire [3:0]  debug_apb_pstrb =
        dap_owns_debug_apb ? dap_apb_pstrb : dbg_pstrb;
    wire        debug_apb_pready;
    wire [31:0] debug_apb_prdata;
    wire        debug_apb_pslverr;
    wire        debug_unit_pready;
    wire [31:0] debug_unit_prdata;
    wire        debug_unit_pslverr;
    wire [31:0] normalized_debug_paddr =
        (debug_apb_paddr[31:16] == 16'b0)
        ? {20'hE000E, debug_apb_paddr[11:0]}
        : debug_apb_paddr;
    wire debug_rom_target =
        (normalized_debug_paddr >= 32'hE00F_F000) &&
        (normalized_debug_paddr <= 32'hE00F_FFFF);
    wire debug_scs_id_target =
        (normalized_debug_paddr >= 32'hE000_EFD0) &&
        (normalized_debug_paddr <= 32'hE000_EFFF);
    wire debug_dwt_id_target =
        (normalized_debug_paddr >= 32'hE000_1FD0) &&
        (normalized_debug_paddr <= 32'hE000_1FFF);
    wire debug_fpb_id_target =
        (normalized_debug_paddr >= 32'hE000_2FD0) &&
        (normalized_debug_paddr <= 32'hE000_2FFF);
    wire debug_virtual_target =
        debug_rom_target || debug_scs_id_target ||
        debug_dwt_id_target || debug_fpb_id_target;
    wire debug_coredebug_target =
        (normalized_debug_paddr >= 32'hE000_EDF0) &&
        (normalized_debug_paddr <= 32'hE000_EDFF);
    wire debug_system_target =
        ((normalized_debug_paddr >= 32'hE000_1000) &&
         (normalized_debug_paddr <= 32'hE000_1FFF)) ||
        ((normalized_debug_paddr >= 32'hE000_2000) &&
         (normalized_debug_paddr <= 32'hE000_2FFF));
    wire debug_scs_target =
        (normalized_debug_paddr >= 32'hE000_E000) &&
        (normalized_debug_paddr <= 32'hE000_EFFF) &&
        !debug_coredebug_target;
    wire debug_apb_unmapped =
        !debug_coredebug_target &&
        !debug_system_target &&
        !debug_scs_target &&
        !debug_virtual_target;
    wire debug_virtual_pready;
    wire [31:0] debug_virtual_prdata;
    wire debug_virtual_pslverr;

    assign dap_apb_pready = dap_system_psel ?
                            dap_system_pready : debug_apb_pready;
    assign dap_apb_prdata = dap_system_psel ?
                            dap_system_prdata : debug_apb_prdata;
    assign dap_apb_pslverr = dap_system_psel ?
                             dap_system_pslverr : debug_apb_pslverr;

    wire        core_debug_ppb_pready;
    wire [31:0] core_debug_ppb_prdata;
    wire        core_debug_ppb_pslverr;

    assign debug_apb_pready =
        debug_apb_unmapped
        ? (debug_apb_psel && debug_apb_penable)
        : debug_virtual_target
          ? debug_virtual_pready
        : debug_coredebug_target
          ? debug_unit_pready
          : core_debug_ppb_pready;
    assign debug_apb_prdata =
        debug_virtual_target ? debug_virtual_prdata :
        debug_coredebug_target ? debug_unit_prdata :
                                 core_debug_ppb_prdata;
    assign debug_apb_pslverr =
        (debug_apb_unmapped &&
         debug_apb_psel && debug_apb_penable) ||
        (debug_virtual_target && debug_virtual_pslverr) ||
        (debug_coredebug_target && debug_unit_pslverr) ||
        ((debug_system_target || debug_scs_target) &&
         core_debug_ppb_pslverr);

    assign dbg_pready = dap_owns_debug_apb ? 1'b0 : debug_apb_pready;
    assign dbg_prdata = dap_owns_debug_apb ? 32'b0 : debug_apb_prdata;
    assign dbg_pslverr = dap_owns_debug_apb ? 1'b0 : debug_apb_pslverr;

    wire [31:0] instr_cpu_rdata;
    wire        instr_cache_ready;
    wire        instr_cache_error;
    wire        instr_maint_ready;
    wire        instr_maint_error;

    wire        instr_burst_req;
    wire [31:0] instr_burst_addr;
    wire        instr_burst_we;
    wire [3:0]  instr_burst_len;
    wire [127:0] instr_burst_wdata;
    wire [15:0] instr_burst_wstrb;
    wire [127:0] instr_burst_rdata;
    wire        instr_burst_ready;
    wire        instr_burst_error;

    wire [31:0] data_cpu_rdata;
    wire        data_cache_ready;
    wire        data_cache_error;
    wire        data_maint_ready;
    wire        data_maint_error;

    wire        data_burst_req;
    wire [31:0] data_burst_addr;
    wire        data_burst_we;
    wire [3:0]  data_burst_len;
    wire [127:0] data_burst_wdata;
    wire [15:0] data_burst_wstrb;
    wire [127:0] data_burst_rdata;
    wire        data_burst_ready;
    wire        data_burst_error;

    wire [127:0] data_master_rdata;
    wire        data_master_ready;
    wire        data_master_error;
    wire [127:0] data_apb_rdata;
    wire        data_apb_ready;
    wire        data_apb_error;

    wire        peripheral_apb_psel;
    wire        peripheral_apb_penable;
    wire        peripheral_apb_pwrite;
    wire [31:0] peripheral_apb_paddr;
    wire [31:0] peripheral_apb_pwdata;
    wire [3:0]  peripheral_apb_pstrb;
    wire        peripheral_apb_pready;
    wire [31:0] peripheral_apb_prdata;
    wire        peripheral_apb_pslverr;

    wire        uart_apb_pready;
    wire [31:0] uart_apb_prdata;
    wire        uart_apb_pslverr;
    wire        uart_selected =
        (peripheral_apb_paddr[31:12] == UART_ADDRESS_PAGE);

    wire [0:0]  data_axi_awid;
    wire [31:0] data_axi_awaddr;
    wire [3:0]  data_axi_awlen;
    wire [2:0]  data_axi_awsize;
    wire [1:0]  data_axi_awburst;
    wire [2:0]  data_axi_awprot;
    wire        data_axi_awvalid;
    wire        data_axi_awready;
    wire [31:0] data_axi_wdata;
    wire [3:0]  data_axi_wstrb;
    wire        data_axi_wlast;
    wire        data_axi_wvalid;
    wire        data_axi_wready;
    wire [0:0]  data_axi_bid;
    wire [1:0]  data_axi_bresp;
    wire        data_axi_bvalid;
    wire        data_axi_bready;
    wire [0:0]  data_axi_arid;
    wire [31:0] data_axi_araddr;
    wire [3:0]  data_axi_arlen;
    wire [2:0]  data_axi_arsize;
    wire [1:0]  data_axi_arburst;
    wire [2:0]  data_axi_arprot;
    wire        data_axi_arvalid;
    wire        data_axi_arready;
    wire [0:0]  data_axi_rid;
    wire [31:0] data_axi_rdata;
    wire [1:0]  data_axi_rresp;
    wire        data_axi_rlast;
    wire        data_axi_rvalid;
    wire        data_axi_rready;

    wire [0:0]  qspi_axi_awid;
    wire [31:0] qspi_axi_awaddr;
    wire [3:0]  qspi_axi_awlen;
    wire [2:0]  qspi_axi_awsize;
    wire [1:0]  qspi_axi_awburst;
    wire [2:0]  qspi_axi_awprot;
    wire        qspi_axi_awvalid;
    wire        qspi_axi_awready;
    wire [31:0] qspi_axi_wdata;
    wire [3:0]  qspi_axi_wstrb;
    wire        qspi_axi_wlast;
    wire        qspi_axi_wvalid;
    wire        qspi_axi_wready;
    wire [0:0]  qspi_axi_bid;
    wire [1:0]  qspi_axi_bresp;
    wire        qspi_axi_bvalid;
    wire        qspi_axi_bready;
    wire [0:0]  qspi_axi_arid;
    wire [31:0] qspi_axi_araddr;
    wire [3:0]  qspi_axi_arlen;
    wire [2:0]  qspi_axi_arsize;
    wire [1:0]  qspi_axi_arburst;
    wire [2:0]  qspi_axi_arprot;
    wire        qspi_axi_arvalid;
    wire        qspi_axi_arready;
    wire [0:0]  qspi_axi_rid;
    wire [31:0] qspi_axi_rdata;
    wire [1:0]  qspi_axi_rresp;
    wire        qspi_axi_rlast;
    wire        qspi_axi_rvalid;
    wire        qspi_axi_rready;

    wire [0:0]  gpio_axi_awid;
    wire [31:0] gpio_axi_awaddr;
    wire [3:0]  gpio_axi_awlen;
    wire [2:0]  gpio_axi_awsize;
    wire [1:0]  gpio_axi_awburst;
    wire [2:0]  gpio_axi_awprot;
    wire        gpio_axi_awvalid;
    wire        gpio_axi_awready;
    wire [31:0] gpio_axi_wdata;
    wire [3:0]  gpio_axi_wstrb;
    wire        gpio_axi_wlast;
    wire        gpio_axi_wvalid;
    wire        gpio_axi_wready;
    wire [0:0]  gpio_axi_bid;
    wire [1:0]  gpio_axi_bresp;
    wire        gpio_axi_bvalid;
    wire        gpio_axi_bready;
    wire [0:0]  gpio_axi_arid;
    wire [31:0] gpio_axi_araddr;
    wire [3:0]  gpio_axi_arlen;
    wire [2:0]  gpio_axi_arsize;
    wire [1:0]  gpio_axi_arburst;
    wire [2:0]  gpio_axi_arprot;
    wire        gpio_axi_arvalid;
    wire        gpio_axi_arready;
    wire [0:0]  gpio_axi_rid;
    wire [31:0] gpio_axi_rdata;
    wire [1:0]  gpio_axi_rresp;
    wire        gpio_axi_rlast;
    wire        gpio_axi_rvalid;
    wire        gpio_axi_rready;

    wire [31:0] data_ahb_master_haddr;
    wire [2:0]  data_ahb_master_hburst;
    wire [2:0]  data_ahb_master_hsize;
    wire [1:0]  data_ahb_master_htrans;
    wire        data_ahb_master_hwrite;
    wire [3:0]  data_ahb_master_hprot;
    wire [31:0] data_ahb_master_hwdata;
    wire [3:0]  data_ahb_master_hstrb;
    wire        data_ahb_master_hready;
    wire        data_ahb_master_hresp;
    wire [31:0] data_ahb_master_hrdata;

    wire [31:0] qspi_ahb_haddr;
    wire [2:0]  qspi_ahb_hsize;
    wire [1:0]  qspi_ahb_htrans;
    wire        qspi_ahb_hwrite;
    wire [3:0]  qspi_ahb_hprot;
    wire [31:0] qspi_ahb_hwdata;
    wire [3:0]  qspi_ahb_hstrb;
    wire        qspi_ahb_hready;
    wire        qspi_ahb_hreadyout;
    wire        qspi_ahb_hresp;
    wire [31:0] qspi_ahb_hrdata;

    wire [31:0] flash_i_ahb_haddr;
    wire [2:0]  flash_i_ahb_hsize;
    wire [1:0]  flash_i_ahb_htrans;
    wire        flash_i_ahb_hwrite;
    wire [3:0]  flash_i_ahb_hprot;
    wire [31:0] flash_i_ahb_hwdata;
    wire [3:0]  flash_i_ahb_hstrb;
    wire        flash_i_ahb_hready;
    wire        flash_i_ahb_hreadyout;
    wire        flash_i_ahb_hresp;
    wire [31:0] flash_i_ahb_hrdata;

    wire [31:0] flash_d_ahb_haddr;
    wire [2:0]  flash_d_ahb_hsize;
    wire [1:0]  flash_d_ahb_htrans;
    wire        flash_d_ahb_hwrite;
    wire [3:0]  flash_d_ahb_hprot;
    wire [31:0] flash_d_ahb_hwdata;
    wire [3:0]  flash_d_ahb_hstrb;
    wire        flash_d_ahb_hready;
    wire        flash_d_ahb_hreadyout;
    wire        flash_d_ahb_hresp;
    wire [31:0] flash_d_ahb_hrdata;

    wire        flash_erase_req;
    wire [2:0]  flash_erase_command;
    wire [23:0] flash_erase_address;
    wire        flash_id_req;
    wire        flash_quad_enable_req;
    wire        flash_wren_req;
    wire        flash_reset_req;
    wire        flash_error_clear;
    wire        flash_busy;
    wire        flash_error;
    wire [7:0]  flash_status_sr1;
    wire [31:0] flash_jedec_id;
    wire        flash_quad_enabled;
    wire [31:0] flash_debug_program_data;
    wire [23:0] flash_debug_program_address;
    wire [3:0]  flash_debug_program_wstrb;
    wire [31:0] flash_debug_program_wire_data;
    wire        flash_changed;
    wire        flash_bus_owned;
    wire        flash_xip_dual_mode;
    wire        indirect_qspi_busy;

    wire        indirect_qspi_sclk;
    wire        indirect_qspi_cs_n;
    wire [3:0]  indirect_qspi_io_out;
    wire [3:0]  indirect_qspi_io_oe;
    wire        flash_qspi_sclk;
    wire        flash_qspi_cs_n;
    wire [3:0]  flash_qspi_io_out;
    wire [3:0]  flash_qspi_io_oe;

    wire [31:0] instruction_ahb_haddr;
    wire [2:0]  instruction_ahb_hburst;
    wire [2:0]  instruction_ahb_hsize;
    wire [1:0]  instruction_ahb_htrans;
    wire        instruction_ahb_hwrite;
    wire [3:0]  instruction_ahb_hprot;
    wire [31:0] instruction_ahb_hwdata;
    wire [3:0]  instruction_ahb_hstrb;
    wire        instruction_ahb_hready;
    wire        instruction_ahb_hresp;
    wire [31:0] instruction_ahb_hrdata;

    wire [31:0] gpio_ahb_haddr;
    wire [2:0]  gpio_ahb_hsize;
    wire [1:0]  gpio_ahb_htrans;
    wire        gpio_ahb_hwrite;
    wire [3:0]  gpio_ahb_hprot;
    wire [31:0] gpio_ahb_hwdata;
    wire [3:0]  gpio_ahb_hstrb;
    wire        gpio_ahb_hready;
    wire        gpio_ahb_hreadyout;
    wire        gpio_ahb_hresp;
    wire [31:0] gpio_ahb_hrdata;

    // Coherence control holds every CPU-side cache request while the updated
    // data line is ordered against the instruction cache. The triggering data
    // write itself is allowed to complete.
    reg         coherence_active_q;
    reg  [2:0]  coherence_state_q;
    reg  [31:0] coherence_addr_q;
    reg         data_maint_req_q;
    reg         instr_maint_req_q;
    reg         instr_maint_all_q;
    reg         flash_changed_pending_q;

    localparam [2:0] COHERENCE_IDLE       = 3'd0;
    localparam [2:0] COHERENCE_DATA_CLEAN = 3'd1;
    localparam [2:0] COHERENCE_I_INVALID  = 3'd2;
    wire data_request_is_apb =
        (core_data_addr[31:20] == 12'hE00) &&
        (core_data_addr[19:16] >= 4'h4);
    wire data_request_is_flash =
        ENABLE_QSPI_FLASH &&
        (core_data_addr >= FLASH_BASE) &&
        (core_data_addr < FLASH_END);
    wire data_request_is_internal_peripheral =
        (core_data_addr[31:12] == QSPI_ADDRESS_PAGE) ||
        (core_data_addr[31:12] == GPIO_ADDRESS_PAGE) ||
        data_request_is_flash;
    wire data_request_is_peripheral =
        data_request_is_apb ||
        data_request_is_internal_peripheral;
    wire data_mem_is_apb =
        (data_burst_addr[31:20] == 12'hE00) &&
        (data_burst_addr[19:16] >= 4'h4);
    wire data_to_apb = data_burst_req && data_mem_is_apb;
    wire data_to_axi = data_burst_req && !data_mem_is_apb;

    // Use the final architectural attributes from the MPU/default map. This
    // preserves explicit C=1/B=0 write-through regions even when their
    // address lies in a RAM range whose default policy is write-back.
    wire data_write_policy =
        ENABLE_DCACHE && !data_request_is_peripheral &&
        data_cacheable && data_bufferable;

    wire direct_data_ready =
        data_request_is_apb ? data_apb_ready : data_master_ready;
    wire direct_data_error =
        data_request_is_apb ? data_apb_error : data_master_error;
    wire data_write_completed =
        core_data_req && core_data_we &&
        (ENABLE_DCACHE ?
            (data_cache_ready && !data_cache_error) :
            (direct_data_ready && !direct_data_error)) &&
        !data_request_is_peripheral;
    wire data_write_targets_flash =
        (core_data_addr >= FLASH_BASE) && (core_data_addr < FLASH_END);
    wire data_write_needs_coherence =
        ENABLE_CACHES && data_write_completed &&
        ((ENABLE_DCACHE && data_cacheable && data_bufferable) ||
         !CACHE_FLASH_ONLY || data_write_targets_flash);
    wire coherence_gate =
        ENABLE_CACHES &&
        (coherence_active_q || data_write_needs_coherence);

    wire instr_cpu_req =
        ENABLE_CACHES && core_instr_req && !coherence_gate;
    wire data_cpu_req =
        ENABLE_DCACHE && core_data_req && !coherence_active_q;

    assign core_instr_rdata =
        ENABLE_CACHES ? instr_cpu_rdata : instr_burst_rdata[31:0];
    assign core_instr_ready =
        ENABLE_CACHES ? (instr_cache_ready && !coherence_gate)
                      : instr_burst_ready;
    assign core_instr_error =
        ENABLE_CACHES ? (instr_cache_error && !coherence_gate)
                      : instr_burst_error;
    assign core_data_rdata =
        ENABLE_DCACHE ? data_cpu_rdata :
        data_request_is_apb ? data_apb_rdata[31:0]
                            : data_master_rdata[31:0];
    assign core_data_ready =
        ENABLE_DCACHE ? (data_cache_ready && !coherence_active_q) :
        direct_data_ready;
    assign core_data_error =
        ENABLE_DCACHE ? (data_cache_error && !coherence_active_q) :
        direct_data_error;

    assign data_burst_rdata =
        data_mem_is_apb ? data_apb_rdata : data_master_rdata;
    assign data_burst_ready =
        data_mem_is_apb ? data_apb_ready : data_master_ready;
    assign data_burst_error =
        data_mem_is_apb ? data_apb_error : data_master_error;

    generate
        if (USE_AHB) begin : g_ahb_data_fabric
            localparam [1:0] AHB_OWNER_IDLE  = 2'd0;
            localparam [1:0] AHB_OWNER_CPU   = 2'd1;
            localparam [1:0] AHB_OWNER_DEBUG = 2'd2;

            reg [1:0] ahb_owner_q;
            wire owner_debug =
                (ahb_owner_q == AHB_OWNER_DEBUG);
            wire cpu_transfer_active =
                (data_ahb_master_htrans != 2'b00);
            wire debug_transfer_active =
                (debug_ahb_htrans != 2'b00);

            wire [31:0] fabric_haddr =
                owner_debug ? debug_ahb_haddr : data_ahb_master_haddr;
            wire [2:0] fabric_hburst =
                owner_debug ? debug_ahb_hburst : data_ahb_master_hburst;
            wire [2:0] fabric_hsize =
                owner_debug ? debug_ahb_hsize : data_ahb_master_hsize;
            wire [1:0] fabric_htrans =
                owner_debug ? debug_ahb_htrans : data_ahb_master_htrans;
            wire fabric_hwrite =
                owner_debug ? debug_ahb_hwrite : data_ahb_master_hwrite;
            wire [3:0] fabric_hprot =
                owner_debug ? debug_ahb_hprot : data_ahb_master_hprot;
            wire [31:0] fabric_hwdata =
                owner_debug ? debug_ahb_hwdata : data_ahb_master_hwdata;
            wire [3:0] fabric_hstrb =
                owner_debug ? debug_ahb_hstrb : data_ahb_master_hstrb;

            // Internal AHB device decode. A burst master holds its address
            // until completion, making the address a stable route select.
            wire data_mem_is_qspi =
                (fabric_haddr[31:12] == QSPI_ADDRESS_PAGE);
            wire data_mem_is_gpio =
                (fabric_haddr[31:12] == GPIO_ADDRESS_PAGE);
            wire data_mem_is_flash =
                ENABLE_QSPI_FLASH &&
                (fabric_haddr >= FLASH_BASE) &&
                (fabric_haddr < FLASH_END);
            wire data_mem_is_internal =
                data_mem_is_qspi || data_mem_is_gpio ||
                data_mem_is_flash;

            wire fabric_hready =
                data_mem_is_qspi ? qspi_ahb_hreadyout :
                data_mem_is_gpio ? gpio_ahb_hreadyout :
                data_mem_is_flash ? flash_d_ahb_hreadyout :
                                   m_ahb_d_hready;
            wire fabric_hresp =
                data_mem_is_qspi ? qspi_ahb_hresp :
                data_mem_is_gpio ? gpio_ahb_hresp :
                data_mem_is_flash ? flash_d_ahb_hresp :
                                   m_ahb_d_hresp;
            wire [31:0] fabric_hrdata =
                data_mem_is_qspi ? qspi_ahb_hrdata :
                data_mem_is_gpio ? gpio_ahb_hrdata :
                data_mem_is_flash ? flash_d_ahb_hrdata :
                                   m_ahb_d_hrdata;

            always @(posedge clk or negedge reset_n) begin
                if (!reset_n) begin
                    ahb_owner_q <= AHB_OWNER_IDLE;
                end else begin
                    case (ahb_owner_q)
                        AHB_OWNER_IDLE: begin
                            if (debug_transfer_active)
                                ahb_owner_q <= AHB_OWNER_DEBUG;
                            else if (cpu_transfer_active)
                                ahb_owner_q <= AHB_OWNER_CPU;
                        end

                        AHB_OWNER_CPU: begin
                            if (fabric_hready)
                                ahb_owner_q <= AHB_OWNER_IDLE;
                        end

                        AHB_OWNER_DEBUG: begin
                            if (fabric_hready && debug_ahb_data_phase)
                                ahb_owner_q <= AHB_OWNER_IDLE;
                        end

                        default: ahb_owner_q <= AHB_OWNER_IDLE;
                    endcase
                end
            end

            assign data_ahb_master_hready =
                (owner_debug ||
                 ((ahb_owner_q == AHB_OWNER_IDLE) &&
                  debug_transfer_active)) ? 1'b0 : fabric_hready;
            assign data_ahb_master_hresp = fabric_hresp;
            assign data_ahb_master_hrdata = fabric_hrdata;
            assign debug_ahb_hready =
                owner_debug ? fabric_hready : 1'b0;
            assign debug_ahb_hresp = fabric_hresp;
            assign debug_ahb_hrdata = fabric_hrdata;

            assign qspi_ahb_haddr  = fabric_haddr;
            assign qspi_ahb_hsize  = fabric_hsize;
            assign qspi_ahb_htrans =
                fabric_htrans & {2{data_mem_is_qspi}};
            assign qspi_ahb_hwrite = fabric_hwrite;
            assign qspi_ahb_hprot  = fabric_hprot;
            assign qspi_ahb_hwdata = fabric_hwdata;
            assign qspi_ahb_hstrb  = fabric_hstrb;
            assign qspi_ahb_hready = fabric_hready;

            assign gpio_ahb_haddr  = fabric_haddr;
            assign gpio_ahb_hsize  = fabric_hsize;
            assign gpio_ahb_htrans =
                fabric_htrans & {2{data_mem_is_gpio}};
            assign gpio_ahb_hwrite = fabric_hwrite;
            assign gpio_ahb_hprot  = fabric_hprot;
            assign gpio_ahb_hwdata = fabric_hwdata;
            assign gpio_ahb_hstrb  = fabric_hstrb;
            assign gpio_ahb_hready = fabric_hready;

            assign flash_d_ahb_haddr  = fabric_haddr;
            assign flash_d_ahb_hsize  = fabric_hsize;
            assign flash_d_ahb_htrans =
                fabric_htrans & {2{data_mem_is_flash}};
            assign flash_d_ahb_hwrite = fabric_hwrite;
            assign flash_d_ahb_hprot  = fabric_hprot;
            assign flash_d_ahb_hwdata = fabric_hwdata;
            assign flash_d_ahb_hstrb  = fabric_hstrb;
            assign flash_d_ahb_hready = 1'b1;

            assign m_ahb_d_haddr  = fabric_haddr;
            assign m_ahb_d_hburst = fabric_hburst;
            assign m_ahb_d_hsize  = fabric_hsize;
            assign m_ahb_d_htrans =
                fabric_htrans & {2{!data_mem_is_internal}};
            assign m_ahb_d_hwrite = fabric_hwrite;
            assign m_ahb_d_hprot  = fabric_hprot;
            assign m_ahb_d_hwdata = fabric_hwdata;
            assign m_ahb_d_hstrb  = fabric_hstrb;

            // Keep the unused AXI inputs of the selected AHB peripherals at a
            // defined value so the reduced Tang configuration elaborates
            // without undriven internal nets.
            assign qspi_axi_awid    = 1'b0;
            assign qspi_axi_awaddr  = 32'b0;
            assign qspi_axi_awlen   = 4'b0;
            assign qspi_axi_awsize  = 3'b010;
            assign qspi_axi_awburst = 2'b01;
            assign qspi_axi_awprot  = 3'b0;
            assign qspi_axi_awvalid = 1'b0;
            assign qspi_axi_wdata   = 32'b0;
            assign qspi_axi_wstrb   = 4'b0;
            assign qspi_axi_wlast   = 1'b0;
            assign qspi_axi_wvalid  = 1'b0;
            assign qspi_axi_bready  = 1'b0;
            assign qspi_axi_arid    = 1'b0;
            assign qspi_axi_araddr  = 32'b0;
            assign qspi_axi_arlen   = 4'b0;
            assign qspi_axi_arsize  = 3'b010;
            assign qspi_axi_arburst = 2'b01;
            assign qspi_axi_arprot  = 3'b0;
            assign qspi_axi_arvalid = 1'b0;
            assign qspi_axi_rready  = 1'b0;

            assign gpio_axi_awid    = 1'b0;
            assign gpio_axi_awaddr  = 32'b0;
            assign gpio_axi_awlen   = 4'b0;
            assign gpio_axi_awsize  = 3'b010;
            assign gpio_axi_awburst = 2'b01;
            assign gpio_axi_awprot  = 3'b0;
            assign gpio_axi_awvalid = 1'b0;
            assign gpio_axi_wdata   = 32'b0;
            assign gpio_axi_wstrb   = 4'b0;
            assign gpio_axi_wlast   = 1'b0;
            assign gpio_axi_wvalid  = 1'b0;
            assign gpio_axi_bready  = 1'b0;
            assign gpio_axi_arid    = 1'b0;
            assign gpio_axi_araddr  = 32'b0;
            assign gpio_axi_arlen   = 4'b0;
            assign gpio_axi_arsize  = 3'b010;
            assign gpio_axi_arburst = 2'b01;
            assign gpio_axi_arprot  = 3'b0;
            assign gpio_axi_arvalid = 1'b0;
            assign gpio_axi_rready  = 1'b0;

            assign data_axi_wdata = 32'b0;
            assign data_axi_wstrb = 4'b0;
        end else begin : g_axi_data_fabric
            // Internal device AXI decode. The cache burst master permits one
            // outstanding command and holds the address until completion, so
            // the address is a stable route select for every AXI channel.
            wire data_mem_is_qspi =
                (data_burst_addr[31:12] == QSPI_ADDRESS_PAGE);
            wire data_mem_is_gpio =
                (data_burst_addr[31:12] == GPIO_ADDRESS_PAGE);
            wire data_mem_is_internal_axi =
                data_mem_is_qspi || data_mem_is_gpio;

            assign qspi_axi_awid    = data_axi_awid;
            assign qspi_axi_awaddr  = data_axi_awaddr;
            assign qspi_axi_awlen   = data_axi_awlen;
            assign qspi_axi_awsize  = data_axi_awsize;
            assign qspi_axi_awburst = data_axi_awburst;
            assign qspi_axi_awprot  = data_axi_awprot;
            assign qspi_axi_awvalid = data_axi_awvalid && data_mem_is_qspi;
            assign qspi_axi_bready  = data_axi_bready && data_mem_is_qspi;
            assign qspi_axi_arid    = data_axi_arid;
            assign qspi_axi_araddr  = data_axi_araddr;
            assign qspi_axi_arlen   = data_axi_arlen;
            assign qspi_axi_arsize  = data_axi_arsize;
            assign qspi_axi_arburst = data_axi_arburst;
            assign qspi_axi_arprot  = data_axi_arprot;
            assign qspi_axi_arvalid = data_axi_arvalid && data_mem_is_qspi;
            assign qspi_axi_rready  = data_axi_rready && data_mem_is_qspi;

            assign gpio_axi_awid    = data_axi_awid;
            assign gpio_axi_awaddr  = data_axi_awaddr;
            assign gpio_axi_awlen   = data_axi_awlen;
            assign gpio_axi_awsize  = data_axi_awsize;
            assign gpio_axi_awburst = data_axi_awburst;
            assign gpio_axi_awprot  = data_axi_awprot;
            assign gpio_axi_awvalid = data_axi_awvalid && data_mem_is_gpio;
            assign gpio_axi_bready  = data_axi_bready && data_mem_is_gpio;
            assign gpio_axi_arid    = data_axi_arid;
            assign gpio_axi_araddr  = data_axi_araddr;
            assign gpio_axi_arlen   = data_axi_arlen;
            assign gpio_axi_arsize  = data_axi_arsize;
            assign gpio_axi_arburst = data_axi_arburst;
            assign gpio_axi_arprot  = data_axi_arprot;
            assign gpio_axi_arvalid = data_axi_arvalid && data_mem_is_gpio;
            assign gpio_axi_rready  = data_axi_rready && data_mem_is_gpio;

            assign qspi_axi_wvalid = data_axi_wvalid && data_mem_is_qspi;
            assign qspi_axi_wlast  = data_axi_wlast;
            assign qspi_axi_wdata  = data_axi_wdata;
            assign qspi_axi_wstrb  = data_axi_wstrb;
            assign gpio_axi_wvalid = data_axi_wvalid && data_mem_is_gpio;
            assign gpio_axi_wlast  = data_axi_wlast;
            assign gpio_axi_wdata  = data_axi_wdata;
            assign gpio_axi_wstrb  = data_axi_wstrb;

            // The W25Q64 XIP engine is an AHB-Lite target and is selected only
            // by the Tang AHB profile. Keep its data port quiescent here.
            assign flash_d_ahb_haddr  = 32'b0;
            assign flash_d_ahb_hsize  = 3'b010;
            assign flash_d_ahb_htrans = 2'b00;
            assign flash_d_ahb_hwrite = 1'b0;
            assign flash_d_ahb_hprot  = 4'b0011;
            assign flash_d_ahb_hwdata = 32'b0;
            assign flash_d_ahb_hstrb  = 4'b0;
            assign flash_d_ahb_hready = 1'b1;

            assign data_axi_awready =
                data_mem_is_qspi ? qspi_axi_awready :
                data_mem_is_gpio ? gpio_axi_awready :
                                   m_axi_d_awready;
            assign data_axi_wready =
                data_mem_is_qspi ? qspi_axi_wready :
                data_mem_is_gpio ? gpio_axi_wready :
                                   m_axi_d_wready;
            assign data_axi_bid =
                data_mem_is_qspi ? qspi_axi_bid :
                data_mem_is_gpio ? gpio_axi_bid :
                                   m_axi_d_bid;
            assign data_axi_bresp =
                data_mem_is_qspi ? qspi_axi_bresp :
                data_mem_is_gpio ? gpio_axi_bresp :
                                   m_axi_d_bresp;
            assign data_axi_bvalid =
                data_mem_is_qspi ? qspi_axi_bvalid :
                data_mem_is_gpio ? gpio_axi_bvalid :
                                   m_axi_d_bvalid;
            assign data_axi_arready =
                data_mem_is_qspi ? qspi_axi_arready :
                data_mem_is_gpio ? gpio_axi_arready :
                                   m_axi_d_arready;
            assign data_axi_rid =
                data_mem_is_qspi ? qspi_axi_rid :
                data_mem_is_gpio ? gpio_axi_rid :
                                   m_axi_d_rid;
            assign data_axi_rdata =
                data_mem_is_qspi ? qspi_axi_rdata :
                data_mem_is_gpio ? gpio_axi_rdata :
                                   m_axi_d_rdata;
            assign data_axi_rresp =
                data_mem_is_qspi ? qspi_axi_rresp :
                data_mem_is_gpio ? gpio_axi_rresp :
                                   m_axi_d_rresp;
            assign data_axi_rlast =
                data_mem_is_qspi ? qspi_axi_rlast :
                data_mem_is_gpio ? gpio_axi_rlast :
                                   m_axi_d_rlast;
            assign data_axi_rvalid =
                data_mem_is_qspi ? qspi_axi_rvalid :
                data_mem_is_gpio ? gpio_axi_rvalid :
                                   m_axi_d_rvalid;

            assign m_axi_d_awid    = data_axi_awid;
            assign m_axi_d_awaddr  = data_axi_awaddr;
            assign m_axi_d_awlen   = data_axi_awlen;
            assign m_axi_d_awsize  = data_axi_awsize;
            assign m_axi_d_awburst = data_axi_awburst;
            assign m_axi_d_awprot  = data_axi_awprot;
            assign m_axi_d_awvalid =
                data_axi_awvalid && !data_mem_is_internal_axi;
            assign m_axi_d_wdata   = data_axi_wdata;
            assign m_axi_d_wstrb   = data_axi_wstrb;
            assign m_axi_d_wlast   = data_axi_wlast;
            assign m_axi_d_wvalid =
                data_axi_wvalid && !data_mem_is_internal_axi;
            assign m_axi_d_bready =
                data_axi_bready && !data_mem_is_internal_axi;
            assign m_axi_d_arid    = data_axi_arid;
            assign m_axi_d_araddr  = data_axi_araddr;
            assign m_axi_d_arlen   = data_axi_arlen;
            assign m_axi_d_arsize  = data_axi_arsize;
            assign m_axi_d_arburst = data_axi_arburst;
            assign m_axi_d_arprot  = data_axi_arprot;
            assign m_axi_d_arvalid =
                data_axi_arvalid && !data_mem_is_internal_axi;
            assign m_axi_d_rready =
                data_axi_rready && !data_mem_is_internal_axi;

            assign m_ahb_i_haddr  = 32'b0;
            assign m_ahb_i_hburst = 3'b0;
            assign m_ahb_i_hsize  = 3'b0;
            assign m_ahb_i_htrans = 2'b0;
            assign m_ahb_i_hwrite = 1'b0;
            assign m_ahb_i_hprot  = 4'b0;
            assign m_ahb_i_hwdata = 32'b0;
            assign m_ahb_i_hstrb  = 4'b0;
            assign flash_i_ahb_haddr  = 32'b0;
            assign flash_i_ahb_hsize  = 3'b010;
            assign flash_i_ahb_htrans = 2'b00;
            assign flash_i_ahb_hwrite = 1'b0;
            assign flash_i_ahb_hprot  = 4'b0010;
            assign flash_i_ahb_hwdata = 32'b0;
            assign flash_i_ahb_hstrb  = 4'b0;
            assign flash_i_ahb_hready = 1'b1;
            assign m_ahb_d_haddr  = 32'b0;
            assign m_ahb_d_hburst = 3'b0;
            assign m_ahb_d_hsize  = 3'b0;
            assign m_ahb_d_htrans = 2'b0;
            assign m_ahb_d_hwrite = 1'b0;
            assign m_ahb_d_hprot  = 4'b0;
            assign m_ahb_d_hwdata = 32'b0;
            assign m_ahb_d_hstrb  = 4'b0;
            assign data_ahb_master_hready = 1'b1;
            assign data_ahb_master_hresp  = 1'b0;
            assign data_ahb_master_hrdata = 32'b0;
        end
    endgenerate

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            coherence_active_q <= 1'b0;
            coherence_state_q  <= COHERENCE_IDLE;
            coherence_addr_q   <= 32'b0;
            data_maint_req_q   <= 1'b0;
            instr_maint_req_q  <= 1'b0;
            instr_maint_all_q  <= 1'b0;
            flash_changed_pending_q <= 1'b0;
        end else begin
            if (ENABLE_CACHES && flash_changed)
                flash_changed_pending_q <= 1'b1;

            case (coherence_state_q)
                COHERENCE_IDLE: begin
                    if (data_write_needs_coherence) begin
                        coherence_active_q <= 1'b1;
                        coherence_addr_q   <= core_data_addr;
                        instr_maint_all_q  <= 1'b0;
                        if (data_write_policy) begin
                            data_maint_req_q  <= 1'b1;
                            coherence_state_q <= COHERENCE_DATA_CLEAN;
                        end else begin
                            instr_maint_req_q <= 1'b1;
                            coherence_state_q <= COHERENCE_I_INVALID;
                        end
                    end else if (ENABLE_CACHES &&
                                 flash_changed_pending_q) begin
                        flash_changed_pending_q <= 1'b0;
                        coherence_active_q <= 1'b1;
                        coherence_addr_q   <= 32'b0;
                        instr_maint_all_q  <= 1'b1;
                        instr_maint_req_q  <= 1'b1;
                        coherence_state_q  <= COHERENCE_I_INVALID;
                    end
                end

                COHERENCE_DATA_CLEAN: begin
                    if (data_maint_ready) begin
                        data_maint_req_q  <= 1'b0;
                        instr_maint_req_q <= 1'b1;
                        coherence_state_q <= COHERENCE_I_INVALID;
                    end else if (data_maint_error) begin
                        // A failed clean leaves the data line dirty. Do not
                        // invalidate the instruction line in that state.
                        data_maint_req_q  <= 1'b0;
                        coherence_active_q <= 1'b0;
                        coherence_state_q <= COHERENCE_IDLE;
                    end
                end

                COHERENCE_I_INVALID: begin
                    if (instr_maint_ready || instr_maint_error) begin
                        instr_maint_req_q  <= 1'b0;
                        instr_maint_all_q  <= 1'b0;
                        coherence_active_q <= 1'b0;
                        coherence_state_q  <= COHERENCE_IDLE;
                    end
                end

                default: begin
                    data_maint_req_q   <= 1'b0;
                    instr_maint_req_q  <= 1'b0;
                    instr_maint_all_q  <= 1'b0;
                    coherence_active_q <= 1'b0;
                    coherence_state_q  <= COHERENCE_IDLE;
                end
            endcase
        end
    end

    cortex_m3_core #(
        .ENABLE_MPU(ENABLE_MPU),
        .ENABLE_DEBUG(ENABLE_DEBUG),
        .ENABLE_TRACE(ENABLE_TRACE)
    ) cpu (
        .clk(clk),
        .reset_n(reset_n),
        .instr_req(core_instr_req),
        .instr_addr(core_instr_addr),
        .instr_rdata(core_instr_rdata),
        .instr_ready(core_instr_ready),
        .instr_error(core_instr_error),
        .data_req(core_data_req),
        .data_we(core_data_we),
        .data_addr(core_data_addr),
        .data_wdata(core_data_wdata),
        .data_wstrb(core_data_wstrb),
        .data_rdata(core_data_rdata),
        .data_ready(core_data_ready),
        .data_error(core_data_error),
        .irq(irq),
        .event_in(event_in),
        .debug_halt_request(debug_halt_request),
        .debug_resume_request(debug_resume_request),
        .debug_step_request(debug_step_request),
        .debug_reg_access_valid(debug_reg_access_valid),
        .debug_reg_access_write(debug_reg_access_write),
        .debug_reg_selector(debug_reg_selector),
        .debug_reg_write_data(debug_reg_write_data),
        .debug_enable(debug_enable),
        .debug_trace_enable(debug_trace_enable),
        .debug_vector_catch(debug_vector_catch),
        .debug_ppb_psel(debug_apb_psel &&
                        (debug_system_target || debug_scs_target) &&
                        !debug_virtual_target),
        .debug_ppb_penable(debug_apb_penable),
        .debug_ppb_pwrite(debug_apb_pwrite),
        .debug_ppb_paddr(normalized_debug_paddr),
        .debug_ppb_pwdata(debug_apb_pwdata),
        .debug_ppb_pstrb(debug_apb_pstrb),
        .debug_ppb_pready(core_debug_ppb_pready),
        .debug_ppb_prdata(core_debug_ppb_prdata),
        .debug_ppb_pslverr(core_debug_ppb_pslverr),
        .sleep(sleep),
        .lockup(lockup),
        .fault(fault),
        .core_halted(core_halted),
        .program_counter(program_counter),
        .core_retired(core_retired),
        .core_reg_ready(core_reg_ready),
        .core_reg_read_data(core_reg_read_data),
        .debug_event_valid(core_debug_event_valid),
        .debug_event_kind(),
        .debug_event_pc(),
        .debug_event_address(),
        .debug_event_data(),
        .trace_valid(trace_valid),
        .trace_ready(trace_ready),
        .trace_kind(trace_kind),
        .trace_pc(trace_pc),
        .trace_address(trace_address),
        .trace_data(trace_data),
        .trace_exception(trace_exception),
        .instr_cacheable(core_instr_cacheable),
        .data_cacheable(data_cacheable),
        .data_bufferable(data_bufferable),
        .data_shareable(data_shareable),
        .icache_enable(core_icache_enable),
        .dcache_enable(core_dcache_enable),
        .processor_reset(core_processor_reset)
    );

    generate
        if (CACHE_FLASH_ONLY != 0) begin : g_flash_only_cacheability
            m3_flash_cacheability_gate #(
                .FLASH_BASE(FLASH_BASE),
                .FLASH_END(FLASH_END)
            ) cacheability_gate (
                .requested(core_instr_cacheable),
                .address(core_instr_addr),
                .cacheable(instr_cacheable)
            );
        end else begin : g_default_cacheability
            assign instr_cacheable = core_instr_cacheable;
        end
    endgenerate

    generate
        if (ENABLE_DEBUG) begin : g_debug
            (* keep = 1 *) m3_debug_rom debug_rom (
                .clk(clk),
                .reset_n(reset_n),
                .psel(debug_apb_psel && debug_virtual_target),
                .penable(debug_apb_penable),
                .pwrite(debug_apb_pwrite),
                .paddr(normalized_debug_paddr),
                .pstrb(debug_apb_pstrb),
                .pready(debug_virtual_pready),
                .prdata(debug_virtual_prdata),
                .pslverr(debug_virtual_pslverr)
            );

            m3_debug_unit debug_unit (
                .clk(clk),
                .reset_n(reset_n),
                .paddr(normalized_debug_paddr),
                .pwdata(debug_apb_pwdata),
                .psel(debug_apb_psel && debug_coredebug_target),
                .penable(debug_apb_penable),
                .pwrite(debug_apb_pwrite),
                .pstrb(debug_apb_pstrb),
                .pready(debug_unit_pready),
                .prdata(debug_unit_prdata),
                .pslverr(debug_unit_pslverr),
                .core_halted(core_halted),
                .core_lockup(lockup),
                .core_sleep(sleep),
                .core_retire(core_retired),
                .core_reg_ready(core_reg_ready),
                .core_reg_data(core_reg_read_data),
                .debug_event_valid(core_debug_event_valid),
                .halt_request(debug_halt_request),
                .resume_request(debug_resume_request),
                .step_request(debug_step_request),
                .reg_access_valid(debug_reg_access_valid),
                .reg_access_write(debug_reg_access_write),
                .reg_selector(debug_reg_selector),
                .reg_write_data(debug_reg_write_data),
                .debug_enable(debug_enable),
                .trace_enable(debug_trace_enable),
                .monitor_enable(),
                .monitor_pending(),
                .monitor_step(),
                .monitor_request(),
                .vector_catch(debug_vector_catch)
            );

            m3_swj_dp debug_transport (
                .clk(clk),
                .reset_n(reset_n),
                .swclk(swclk),
                .swdio(swdio),
                .tck(tck),
                .tms(tms),
                .tdi(tdi),
                .tdo(tdo),
                .m_apb_psel(dap_apb_psel),
                .m_apb_penable(dap_apb_penable),
                .m_apb_pwrite(dap_apb_pwrite),
                .m_apb_paddr(dap_apb_paddr),
                .m_apb_pwdata(dap_apb_pwdata),
                .m_apb_pstrb(dap_apb_pstrb),
                .m_apb_pready(dap_apb_pready),
                .m_apb_prdata(dap_apb_prdata),
                .m_apb_pslverr(dap_apb_pslverr),
                .ap_busy(dap_ap_busy),
                .debug_state(dap_debug_state)
            );
        end else begin : g_no_debug
            assign debug_halt_request = 1'b0;
            assign debug_resume_request = 1'b0;
            assign debug_step_request = 1'b0;
            assign debug_reg_access_valid = 1'b0;
            assign debug_reg_access_write = 1'b0;
            assign debug_reg_selector = 7'b0;
            assign debug_reg_write_data = 32'b0;
            assign debug_enable = 1'b0;
            assign debug_trace_enable = 1'b0;
            assign debug_vector_catch = 11'b0;
            assign debug_unit_pready = 1'b0;
            assign debug_unit_prdata = 32'b0;
            assign debug_unit_pslverr = 1'b0;
            assign dap_apb_psel = 1'b0;
            assign dap_apb_penable = 1'b0;
            assign dap_apb_pwrite = 1'b0;
            assign dap_apb_paddr = 32'b0;
            assign dap_apb_pwdata = 32'b0;
            assign dap_apb_pstrb = 4'b0;
            assign dap_ap_busy = 1'b0;
            assign dap_debug_state = 8'b0;
            assign debug_virtual_pready = 1'b0;
            assign debug_virtual_prdata = 32'b0;
            assign debug_virtual_pslverr = 1'b0;
            assign tdo = 1'b0;
        end
    endgenerate

    generate
        if (USE_AHB) begin : g_debug_ahb_bridge
            m3_apb_to_ahb_lite debug_system_bridge (
                .clk(clk),
                .reset_n(reset_n),
                .psel(dap_system_psel),
                .penable(dap_apb_penable),
                .pwrite(dap_apb_pwrite),
                .paddr(dap_apb_paddr),
                .pwdata(dap_apb_pwdata),
                .pstrb(dap_apb_pstrb),
                .pready(dap_system_pready),
                .prdata(dap_system_prdata),
                .pslverr(dap_system_pslverr),
                .m_ahb_haddr(debug_ahb_haddr),
                .m_ahb_hburst(debug_ahb_hburst),
                .m_ahb_hsize(debug_ahb_hsize),
                .m_ahb_htrans(debug_ahb_htrans),
                .m_ahb_hwrite(debug_ahb_hwrite),
                .m_ahb_hprot(debug_ahb_hprot),
                .m_ahb_hwdata(debug_ahb_hwdata),
                .m_ahb_hstrb(debug_ahb_hstrb),
                .m_ahb_data_phase(debug_ahb_data_phase),
                .m_ahb_hready(debug_ahb_hready),
                .m_ahb_hresp(debug_ahb_hresp),
                .m_ahb_hrdata(debug_ahb_hrdata)
            );
        end else begin : g_no_debug_ahb_bridge
            assign dap_system_pready = 1'b1;
            assign dap_system_prdata = 32'b0;
            assign dap_system_pslverr =
                dap_apb_psel && dap_apb_penable;
            assign debug_ahb_haddr = 32'b0;
            assign debug_ahb_hburst = 3'b0;
            assign debug_ahb_hsize = 3'b010;
            assign debug_ahb_htrans = 2'b0;
            assign debug_ahb_hwrite = 1'b0;
            assign debug_ahb_hprot = 4'b0011;
            assign debug_ahb_hwdata = 32'b0;
            assign debug_ahb_hstrb = 4'b0;
            assign debug_ahb_data_phase = 1'b0;
            assign debug_ahb_hready = 1'b1;
            assign debug_ahb_hresp = 1'b0;
            assign debug_ahb_hrdata = 32'b0;
        end
    endgenerate

    generate
        if (ENABLE_CACHES) begin : g_instruction_cache
            m3_instruction_cache instruction_cache (
                .clk(clk),
                // A debugger starts a processor reset without asserting the
                // board-level reset. Clear cached instructions so a DAP-
                // updated boot RAM image is fetched before its first branch.
                .reset_n(reset_n && !core_processor_reset),
                .cache_enable(core_icache_enable),
                .maint_req(instr_maint_req_q),
                .maint_op(M3_MAINT_INVALIDATE),
                .maint_all(instr_maint_all_q),
                .maint_addr(coherence_addr_q),
                .maint_ready(instr_maint_ready),
                .maint_error(instr_maint_error),
                .cpu_req(instr_cpu_req),
                .cpu_addr(core_instr_addr),
                .cpu_cacheable(instr_cacheable),
                .cpu_rdata(instr_cpu_rdata),
                .cpu_ready(instr_cache_ready),
                .cpu_error(instr_cache_error),
                .burst_req(instr_burst_req),
                .burst_addr(instr_burst_addr),
                .burst_we(instr_burst_we),
                .burst_len(instr_burst_len),
                .burst_wdata(instr_burst_wdata),
                .burst_wstrb(instr_burst_wstrb),
                .burst_rdata(instr_burst_rdata),
                .burst_ready(instr_burst_ready),
                .burst_error(instr_burst_error),
                .hit_count(),
                .miss_count()
            );
        end else begin : g_no_instruction_cache
            assign instr_burst_req = core_instr_req;
            // The fetch unit requests halfwords and selects the correct
            // halfword from the returned word. The AXI master only accepts
            // word-aligned commands, so align the physical fetch address.
            assign instr_burst_addr = {core_instr_addr[31:2], 2'b00};
            assign instr_burst_we = 1'b0;
            assign instr_burst_len = 4'b0;
            assign instr_burst_wdata = 128'b0;
            assign instr_burst_wstrb = 16'b0;
            assign instr_cpu_rdata = 32'b0;
            assign instr_cache_ready = 1'b0;
            assign instr_cache_error = 1'b0;
            assign instr_maint_ready = 1'b0;
            assign instr_maint_error = 1'b0;
        end
    endgenerate

    generate
        if (USE_AHB) begin : g_instruction_ahb_master
            m3_ahb_lite_burst_master #(
                .HPROT_VALUE(4'b0010)
            ) instruction_ahb (
                .clk(clk),
                .reset_n(reset_n),
                .burst_req(instr_burst_req),
                .burst_addr(instr_burst_addr),
                .burst_we(instr_burst_we),
                .burst_len(instr_burst_len),
                .burst_wdata(instr_burst_wdata),
                .burst_wstrb(instr_burst_wstrb),
                .burst_rdata(instr_burst_rdata),
                .burst_ready(instr_burst_ready),
                .burst_error(instr_burst_error),
                .m_ahb_haddr(instruction_ahb_haddr),
                .m_ahb_hburst(instruction_ahb_hburst),
                .m_ahb_hsize(instruction_ahb_hsize),
                .m_ahb_htrans(instruction_ahb_htrans),
                .m_ahb_hwrite(instruction_ahb_hwrite),
                .m_ahb_hprot(instruction_ahb_hprot),
                .m_ahb_hwdata(instruction_ahb_hwdata),
                .m_ahb_hstrb(instruction_ahb_hstrb),
                .m_ahb_hready(instruction_ahb_hready),
                .m_ahb_hresp(instruction_ahb_hresp),
                .m_ahb_hrdata(instruction_ahb_hrdata)
            );

            wire instruction_is_flash =
                ENABLE_QSPI_FLASH &&
                (instruction_ahb_haddr >= FLASH_BASE) &&
                (instruction_ahb_haddr < FLASH_END);

            assign flash_i_ahb_haddr  = instruction_ahb_haddr;
            assign flash_i_ahb_hsize  = instruction_ahb_hsize;
            assign flash_i_ahb_htrans =
                instruction_ahb_htrans & {2{instruction_is_flash}};
            assign flash_i_ahb_hwrite = instruction_ahb_hwrite;
            assign flash_i_ahb_hprot  = instruction_ahb_hprot;
            assign flash_i_ahb_hwdata = instruction_ahb_hwdata;
            assign flash_i_ahb_hstrb  = instruction_ahb_hstrb;
            assign flash_i_ahb_hready = 1'b1;

            assign m_ahb_i_haddr  = instruction_ahb_haddr;
            assign m_ahb_i_hburst = instruction_ahb_hburst;
            assign m_ahb_i_hsize  = instruction_ahb_hsize;
            assign m_ahb_i_htrans =
                instruction_ahb_htrans & {2{!instruction_is_flash}};
            assign m_ahb_i_hwrite = instruction_ahb_hwrite;
            assign m_ahb_i_hprot  = instruction_ahb_hprot;
            assign m_ahb_i_hwdata = instruction_ahb_hwdata;
            assign m_ahb_i_hstrb  = instruction_ahb_hstrb;

            assign instruction_ahb_hready =
                instruction_is_flash ? flash_i_ahb_hreadyout :
                                       m_ahb_i_hready;
            assign instruction_ahb_hresp =
                instruction_is_flash ? flash_i_ahb_hresp :
                                       m_ahb_i_hresp;
            assign instruction_ahb_hrdata =
                instruction_is_flash ? flash_i_ahb_hrdata :
                                       m_ahb_i_hrdata;

            assign m_axi_i_awid    = 1'b0;
            assign m_axi_i_awaddr  = 32'b0;
            assign m_axi_i_awlen   = 4'b0;
            assign m_axi_i_awsize  = 3'b0;
            assign m_axi_i_awburst = 2'b0;
            assign m_axi_i_awprot  = 3'b0;
            assign m_axi_i_awvalid = 1'b0;
            assign m_axi_i_wdata   = 32'b0;
            assign m_axi_i_wstrb   = 4'b0;
            assign m_axi_i_wlast   = 1'b0;
            assign m_axi_i_wvalid  = 1'b0;
            assign m_axi_i_bready  = 1'b0;
            assign m_axi_i_arid    = 1'b0;
            assign m_axi_i_araddr  = 32'b0;
            assign m_axi_i_arlen   = 4'b0;
            assign m_axi_i_arsize  = 3'b0;
            assign m_axi_i_arburst = 2'b0;
            assign m_axi_i_arprot  = 3'b0;
            assign m_axi_i_arvalid = 1'b0;
            assign m_axi_i_rready  = 1'b0;
        end else begin : g_instruction_axi_master
            m3_axi4_burst_master instruction_axi (
                .clk(clk),
                .reset_n(reset_n),
                .burst_req(instr_burst_req),
                .burst_addr(instr_burst_addr),
                .burst_we(instr_burst_we),
                .burst_len(instr_burst_len),
                .burst_wdata(instr_burst_wdata),
                .burst_wstrb(instr_burst_wstrb),
                .burst_rdata(instr_burst_rdata),
                .burst_ready(instr_burst_ready),
                .burst_error(instr_burst_error),
                .m_axi_awid(m_axi_i_awid),
                .m_axi_awaddr(m_axi_i_awaddr),
                .m_axi_awlen(m_axi_i_awlen),
                .m_axi_awsize(m_axi_i_awsize),
                .m_axi_awburst(m_axi_i_awburst),
                .m_axi_awprot(m_axi_i_awprot),
                .m_axi_awvalid(m_axi_i_awvalid),
                .m_axi_awready(m_axi_i_awready),
                .m_axi_wdata(m_axi_i_wdata),
                .m_axi_wstrb(m_axi_i_wstrb),
                .m_axi_wlast(m_axi_i_wlast),
                .m_axi_wvalid(m_axi_i_wvalid),
                .m_axi_wready(m_axi_i_wready),
                .m_axi_bid(m_axi_i_bid),
                .m_axi_bresp(m_axi_i_bresp),
                .m_axi_bvalid(m_axi_i_bvalid),
                .m_axi_bready(m_axi_i_bready),
                .m_axi_arid(m_axi_i_arid),
                .m_axi_araddr(m_axi_i_araddr),
                .m_axi_arlen(m_axi_i_arlen),
                .m_axi_arsize(m_axi_i_arsize),
                .m_axi_arburst(m_axi_i_arburst),
                .m_axi_arprot(m_axi_i_arprot),
                .m_axi_arvalid(m_axi_i_arvalid),
                .m_axi_arready(m_axi_i_arready),
                .m_axi_rid(m_axi_i_rid),
                .m_axi_rdata(m_axi_i_rdata),
                .m_axi_rresp(m_axi_i_rresp),
                .m_axi_rlast(m_axi_i_rlast),
                .m_axi_rvalid(m_axi_i_rvalid),
                .m_axi_rready(m_axi_i_rready)
            );
        end
    endgenerate

    generate
        if (ENABLE_DCACHE) begin : g_data_cache
            m3_data_cache data_cache (
                .clk(clk),
                .reset_n(reset_n && !core_processor_reset),
                .cache_enable(core_dcache_enable),
                .write_policy(data_write_policy),
                .maint_req(data_maint_req_q),
                .maint_op(M3_MAINT_CLEAN),
                .maint_all(1'b0),
                .maint_addr(coherence_addr_q),
                .maint_ready(data_maint_ready),
                .maint_error(data_maint_error),
                .cpu_req(data_cpu_req),
                .cpu_addr(core_data_addr),
                .cpu_we(core_data_we),
                .cpu_wdata(core_data_wdata),
                .cpu_wstrb(core_data_wstrb),
                .cpu_cacheable(data_cacheable && !data_request_is_peripheral),
                .cpu_rdata(data_cpu_rdata),
                .cpu_ready(data_cache_ready),
                .cpu_error(data_cache_error),
                .burst_req(data_burst_req),
                .burst_addr(data_burst_addr),
                .burst_we(data_burst_we),
                .burst_len(data_burst_len),
                .burst_wdata(data_burst_wdata),
                .burst_wstrb(data_burst_wstrb),
                .burst_rdata(data_burst_rdata),
                .burst_ready(data_burst_ready),
                .burst_error(data_burst_error),
                .hit_count(),
                .miss_count()
            );
        end else begin : g_no_data_cache
            assign data_burst_req =
                core_data_req && !data_request_is_apb;
            assign data_burst_addr = core_data_addr;
            assign data_burst_we = core_data_we;
            assign data_burst_len = 4'b0;
            assign data_burst_wdata = {96'b0, core_data_wdata};
            assign data_burst_wstrb = {12'b0, core_data_wstrb};
            assign data_cpu_rdata = 32'b0;
            assign data_cache_ready = 1'b0;
            assign data_cache_error = 1'b0;
            assign data_maint_ready = 1'b0;
            assign data_maint_error = 1'b0;
        end
    endgenerate

    generate
        if (USE_AHB) begin : g_data_ahb_master
            m3_ahb_lite_burst_master #(
                .HPROT_VALUE(4'b0011)
            ) data_ahb (
                .clk(clk),
                .reset_n(reset_n),
                .burst_req(data_to_axi),
                .burst_addr(data_burst_addr),
                .burst_we(data_burst_we),
                .burst_len(data_burst_len),
                .burst_wdata(data_burst_wdata),
                .burst_wstrb(data_burst_wstrb),
                .burst_rdata(data_master_rdata),
                .burst_ready(data_master_ready),
                .burst_error(data_master_error),
                .m_ahb_haddr(data_ahb_master_haddr),
                .m_ahb_hburst(data_ahb_master_hburst),
                .m_ahb_hsize(data_ahb_master_hsize),
                .m_ahb_htrans(data_ahb_master_htrans),
                .m_ahb_hwrite(data_ahb_master_hwrite),
                .m_ahb_hprot(data_ahb_master_hprot),
                .m_ahb_hwdata(data_ahb_master_hwdata),
                .m_ahb_hstrb(data_ahb_master_hstrb),
                .m_ahb_hready(data_ahb_master_hready),
                .m_ahb_hresp(data_ahb_master_hresp),
                .m_ahb_hrdata(data_ahb_master_hrdata)
            );

            assign m_axi_d_awid    = 1'b0;
            assign m_axi_d_awaddr  = 32'b0;
            assign m_axi_d_awlen   = 4'b0;
            assign m_axi_d_awsize  = 3'b0;
            assign m_axi_d_awburst = 2'b0;
            assign m_axi_d_awprot  = 3'b0;
            assign m_axi_d_awvalid = 1'b0;
            assign m_axi_d_wdata   = 32'b0;
            assign m_axi_d_wstrb   = 4'b0;
            assign m_axi_d_wlast   = 1'b0;
            assign m_axi_d_wvalid  = 1'b0;
            assign m_axi_d_bready  = 1'b0;
            assign m_axi_d_arid    = 1'b0;
            assign m_axi_d_araddr  = 32'b0;
            assign m_axi_d_arlen   = 4'b0;
            assign m_axi_d_arsize  = 3'b0;
            assign m_axi_d_arburst = 2'b0;
            assign m_axi_d_arprot  = 3'b0;
            assign m_axi_d_arvalid = 1'b0;
            assign m_axi_d_rready  = 1'b0;
        end else begin : g_data_axi_master
            m3_axi4_burst_master data_axi (
                .clk(clk),
                .reset_n(reset_n),
                .burst_req(data_to_axi),
                .burst_addr(data_burst_addr),
                .burst_we(data_burst_we),
                .burst_len(data_burst_len),
                .burst_wdata(data_burst_wdata),
                .burst_wstrb(data_burst_wstrb),
                .burst_rdata(data_master_rdata),
                .burst_ready(data_master_ready),
                .burst_error(data_master_error),
                .m_axi_awid(data_axi_awid),
                .m_axi_awaddr(data_axi_awaddr),
                .m_axi_awlen(data_axi_awlen),
                .m_axi_awsize(data_axi_awsize),
                .m_axi_awburst(data_axi_awburst),
                .m_axi_awprot(data_axi_awprot),
                .m_axi_awvalid(data_axi_awvalid),
                .m_axi_awready(data_axi_awready),
                .m_axi_wdata(data_axi_wdata),
                .m_axi_wstrb(data_axi_wstrb),
                .m_axi_wlast(data_axi_wlast),
                .m_axi_wvalid(data_axi_wvalid),
                .m_axi_wready(data_axi_wready),
                .m_axi_bid(data_axi_bid),
                .m_axi_bresp(data_axi_bresp),
                .m_axi_bvalid(data_axi_bvalid),
                .m_axi_bready(data_axi_bready),
                .m_axi_arid(data_axi_arid),
                .m_axi_araddr(data_axi_araddr),
                .m_axi_arlen(data_axi_arlen),
                .m_axi_arsize(data_axi_arsize),
                .m_axi_arburst(data_axi_arburst),
                .m_axi_arprot(data_axi_arprot),
                .m_axi_arvalid(data_axi_arvalid),
                .m_axi_arready(data_axi_arready),
                .m_axi_rid(data_axi_rid),
                .m_axi_rdata(data_axi_rdata),
                .m_axi_rresp(data_axi_rresp),
                .m_axi_rlast(data_axi_rlast),
                .m_axi_rvalid(data_axi_rvalid),
                .m_axi_rready(data_axi_rready)
            );
        end
    endgenerate

    generate
        if (ENABLE_DCACHE) begin : g_peripheral_burst
            m3_apb_burst_adapter peripheral_apb (
                .clk(clk),
                .reset_n(reset_n),
                .burst_req(data_to_apb),
                .burst_addr(data_burst_addr),
                .burst_we(data_burst_we),
                .burst_len(data_burst_len),
                .burst_wdata(data_burst_wdata),
                .burst_wstrb(data_burst_wstrb),
                .burst_rdata(data_apb_rdata),
                .burst_ready(data_apb_ready),
                .burst_error(data_apb_error),
                .m_apb_psel(peripheral_apb_psel),
                .m_apb_penable(peripheral_apb_penable),
                .m_apb_pwrite(peripheral_apb_pwrite),
                .m_apb_paddr(peripheral_apb_paddr),
                .m_apb_pwdata(peripheral_apb_pwdata),
                .m_apb_pstrb(peripheral_apb_pstrb),
                .m_apb_pready(peripheral_apb_pready),
                .m_apb_prdata(peripheral_apb_prdata),
                .m_apb_pslverr(peripheral_apb_pslverr)
            );
        end else begin : g_peripheral_direct
            m3_apb_bridge peripheral_apb (
                .clk(clk),
                .reset_n(reset_n),
                .cpu_req(core_data_req && data_request_is_apb),
                .cpu_addr(core_data_addr),
                .cpu_we(core_data_we),
                .cpu_wdata(core_data_wdata),
                .cpu_wstrb(core_data_wstrb),
                .cpu_rdata(data_apb_rdata[31:0]),
                .cpu_ready(data_apb_ready),
                .cpu_error(data_apb_error),
                .m_apb_psel(peripheral_apb_psel),
                .m_apb_penable(peripheral_apb_penable),
                .m_apb_pwrite(peripheral_apb_pwrite),
                .m_apb_paddr(peripheral_apb_paddr),
                .m_apb_pwdata(peripheral_apb_pwdata),
                .m_apb_pstrb(peripheral_apb_pstrb),
                .m_apb_pready(peripheral_apb_pready),
                .m_apb_prdata(peripheral_apb_prdata),
                .m_apb_pslverr(peripheral_apb_pslverr)
            );
            assign data_apb_rdata[127:32] = 96'b0;
        end
    endgenerate

    // APB decode. The UART owns only 0xE0041000-0xE0041FFF; all other
    // peripheral-aperture traffic remains visible on the external APB pins.
    assign m_apb_psel    = peripheral_apb_psel && !uart_selected;
    assign m_apb_penable = peripheral_apb_penable && !uart_selected;
    assign m_apb_pwrite  = peripheral_apb_pwrite;
    assign m_apb_paddr   = peripheral_apb_paddr;
    assign m_apb_pwdata  = peripheral_apb_pwdata;
    assign m_apb_pstrb   = peripheral_apb_pstrb;

    assign peripheral_apb_pready =
        uart_selected ? uart_apb_pready : m_apb_pready;
    assign peripheral_apb_prdata =
        uart_selected ? uart_apb_prdata : m_apb_prdata;
    assign peripheral_apb_pslverr =
        uart_selected ? uart_apb_pslverr : m_apb_pslverr;

    m3_uart uart (
        .clk(clk),
        .reset_n(reset_n),
        .psel(peripheral_apb_psel && uart_selected),
        .penable(peripheral_apb_penable),
        .pwrite(peripheral_apb_pwrite),
        .paddr(peripheral_apb_paddr),
        .pwdata(peripheral_apb_pwdata),
        .pstrb(peripheral_apb_pstrb),
        .pready(uart_apb_pready),
        .prdata(uart_apb_prdata),
        .pslverr(uart_apb_pslverr),
        .uart_txd(uart_txd),
        .uart_rxd(uart_rxd),
        .uart_irq(uart_irq)
    );

    m3_qspi #(
        .USE_AHB(USE_AHB)
    ) qspi (
        .clk(clk),
        .reset_n(reset_n),
        .s_axi_awid(qspi_axi_awid),
        .s_axi_awaddr(qspi_axi_awaddr),
        .s_axi_awlen(qspi_axi_awlen),
        .s_axi_awsize(qspi_axi_awsize),
        .s_axi_awburst(qspi_axi_awburst),
        .s_axi_awprot(qspi_axi_awprot),
        .s_axi_awvalid(qspi_axi_awvalid),
        .s_axi_awready(qspi_axi_awready),
        .s_axi_wdata(data_axi_wdata),
        .s_axi_wstrb(data_axi_wstrb),
        .s_axi_wlast(qspi_axi_wlast),
        .s_axi_wvalid(qspi_axi_wvalid),
        .s_axi_wready(qspi_axi_wready),
        .s_axi_bid(qspi_axi_bid),
        .s_axi_bresp(qspi_axi_bresp),
        .s_axi_bvalid(qspi_axi_bvalid),
        .s_axi_bready(qspi_axi_bready),
        .s_axi_arid(qspi_axi_arid),
        .s_axi_araddr(qspi_axi_araddr),
        .s_axi_arlen(qspi_axi_arlen),
        .s_axi_arsize(qspi_axi_arsize),
        .s_axi_arburst(qspi_axi_arburst),
        .s_axi_arprot(qspi_axi_arprot),
        .s_axi_arvalid(qspi_axi_arvalid),
        .s_axi_arready(qspi_axi_arready),
        .s_axi_rid(qspi_axi_rid),
        .s_axi_rdata(qspi_axi_rdata),
        .s_axi_rresp(qspi_axi_rresp),
        .s_axi_rlast(qspi_axi_rlast),
        .s_axi_rvalid(qspi_axi_rvalid),
        .s_axi_rready(qspi_axi_rready),
        .s_ahb_haddr(qspi_ahb_haddr),
        .s_ahb_hsize(qspi_ahb_hsize),
        .s_ahb_htrans(qspi_ahb_htrans),
        .s_ahb_hwrite(qspi_ahb_hwrite),
        .s_ahb_hprot(qspi_ahb_hprot),
        .s_ahb_hwdata(qspi_ahb_hwdata),
        .s_ahb_hstrb(qspi_ahb_hstrb),
        .s_ahb_hready(qspi_ahb_hready),
        .s_ahb_hreadyout(qspi_ahb_hreadyout),
        .s_ahb_hresp(qspi_ahb_hresp),
        .s_ahb_hrdata(qspi_ahb_hrdata),
        .spi_sclk(indirect_qspi_sclk),
        .spi_cs_n(indirect_qspi_cs_n),
        .spi_io_out(indirect_qspi_io_out),
        .spi_io_oe(indirect_qspi_io_oe),
        .spi_io_in(qspi_io_in),
        .qspi_irq(qspi_irq),
        .shared_flash_busy(flash_bus_owned),
        .flash_busy(flash_busy),
        .flash_error(flash_error),
        .flash_status_sr1(flash_status_sr1),
        .flash_jedec_id(flash_jedec_id),
        .flash_quad_enabled(flash_quad_enabled),
        .flash_debug_program_data(flash_debug_program_data),
        .flash_debug_program_address(flash_debug_program_address),
        .flash_debug_program_wstrb(flash_debug_program_wstrb),
        .flash_debug_program_wire_data(flash_debug_program_wire_data),
        .flash_erase_req(flash_erase_req),
        .flash_erase_command(flash_erase_command),
        .flash_erase_address(flash_erase_address),
        .flash_id_req(flash_id_req),
        .flash_quad_enable_req(flash_quad_enable_req),
        .flash_wren_req(flash_wren_req),
        .flash_reset_req(flash_reset_req),
        .flash_xip_mode(flash_xip_dual_mode),
        .flash_error_clear(flash_error_clear),
        .indirect_busy(indirect_qspi_busy)
    );

    generate
        if (ENABLE_QSPI_FLASH) begin : g_qspi_flash
            m3_w25q64_ahb #(
                .XIP_BASE(FLASH_BASE),
                .XIP_SIZE(FLASH_END - FLASH_BASE),
                .CLOCK_DIV(FLASH_CLOCK_DIV)
            ) flash (
                .clk(clk),
                .reset_n(reset_n),

                .i_s_ahb_haddr(flash_i_ahb_haddr),
                .i_s_ahb_hsize(flash_i_ahb_hsize),
                .i_s_ahb_htrans(flash_i_ahb_htrans),
                .i_s_ahb_hwrite(flash_i_ahb_hwrite),
                .i_s_ahb_hprot(flash_i_ahb_hprot),
                .i_s_ahb_hwdata(flash_i_ahb_hwdata),
                .i_s_ahb_hstrb(flash_i_ahb_hstrb),
                .i_s_ahb_hready(flash_i_ahb_hready),
                .i_s_ahb_hreadyout(flash_i_ahb_hreadyout),
                .i_s_ahb_hresp(flash_i_ahb_hresp),
                .i_s_ahb_hrdata(flash_i_ahb_hrdata),

                .d_s_ahb_haddr(flash_d_ahb_haddr),
                .d_s_ahb_hsize(flash_d_ahb_hsize),
                .d_s_ahb_htrans(flash_d_ahb_htrans),
                .d_s_ahb_hwrite(flash_d_ahb_hwrite),
                .d_s_ahb_hprot(flash_d_ahb_hprot),
                .d_s_ahb_hwdata(flash_d_ahb_hwdata),
                .d_s_ahb_hstrb(flash_d_ahb_hstrb),
                .d_s_ahb_hready(flash_d_ahb_hready),
                .d_s_ahb_hreadyout(flash_d_ahb_hreadyout),
                .d_s_ahb_hresp(flash_d_ahb_hresp),
                .d_s_ahb_hrdata(flash_d_ahb_hrdata),

                .spi_sclk(flash_qspi_sclk),
                .spi_cs_n(flash_qspi_cs_n),
                .spi_io_out(flash_qspi_io_out),
                .spi_io_oe(flash_qspi_io_oe),
                .spi_io_in(qspi_io_in),

                .indirect_busy(indirect_qspi_busy),
                .erase_req(flash_erase_req),
                .erase_command(flash_erase_command),
                .erase_address(flash_erase_address),
                .id_req(flash_id_req),
                .quad_enable_req(flash_quad_enable_req),
                .wren_only_req(flash_wren_req),
                .reset_only_req(flash_reset_req),
                .error_clear(flash_error_clear),
                .flash_busy(flash_busy),
                .flash_error(flash_error),
                .flash_status_sr1(flash_status_sr1),
                .flash_jedec_id(flash_jedec_id),
                .flash_quad_enabled(flash_quad_enabled),
                .debug_program_data(flash_debug_program_data),
                .debug_program_address(flash_debug_program_address),
                .debug_program_wstrb(flash_debug_program_wstrb),
                .debug_program_wire_data(flash_debug_program_wire_data),
                .flash_changed(flash_changed),
                .bus_owned(flash_bus_owned),
                .cache_invalidate(core_processor_reset),
                .xip_dual_mode(flash_xip_dual_mode)
            );

            assign qspi_sclk    = flash_bus_owned ?
                                  flash_qspi_sclk : indirect_qspi_sclk;
            assign qspi_cs_n    = flash_bus_owned ?
                                  flash_qspi_cs_n : indirect_qspi_cs_n;
            assign qspi_io_out  = flash_bus_owned ?
                                  flash_qspi_io_out : indirect_qspi_io_out;
            assign qspi_io_oe   = flash_bus_owned ?
                                  flash_qspi_io_oe : indirect_qspi_io_oe;
        end else begin : g_no_qspi_flash
            assign flash_i_ahb_hreadyout = 1'b1;
            assign flash_i_ahb_hresp     = 1'b1;
            assign flash_i_ahb_hrdata    = 32'b0;
            assign flash_d_ahb_hreadyout = 1'b1;
            assign flash_d_ahb_hresp     = 1'b1;
            assign flash_d_ahb_hrdata    = 32'b0;
            assign flash_busy            = 1'b0;
            assign flash_error           = 1'b0;
            assign flash_status_sr1      = 8'b0;
            assign flash_jedec_id        = 32'b0;
            assign flash_quad_enabled    = 1'b0;
            assign flash_debug_program_data = 32'b0;
            assign flash_debug_program_address = 24'b0;
            assign flash_debug_program_wstrb = 4'b0;
            assign flash_debug_program_wire_data = 32'b0;
            assign flash_changed         = 1'b0;
            assign flash_bus_owned       = 1'b0;
            assign qspi_sclk             = indirect_qspi_sclk;
            assign qspi_cs_n             = indirect_qspi_cs_n;
            assign qspi_io_out           = indirect_qspi_io_out;
            assign qspi_io_oe            = indirect_qspi_io_oe;
        end
    endgenerate

    m3_gpio #(
        .USE_AHB(USE_AHB)
    ) gpio (
        .clk(clk),
        .reset_n(reset_n),
        .s_axi_awid(gpio_axi_awid),
        .s_axi_awaddr(gpio_axi_awaddr),
        .s_axi_awlen(gpio_axi_awlen),
        .s_axi_awsize(gpio_axi_awsize),
        .s_axi_awburst(gpio_axi_awburst),
        .s_axi_awprot(gpio_axi_awprot),
        .s_axi_awvalid(gpio_axi_awvalid),
        .s_axi_awready(gpio_axi_awready),
        .s_axi_wdata(data_axi_wdata),
        .s_axi_wstrb(data_axi_wstrb),
        .s_axi_wlast(gpio_axi_wlast),
        .s_axi_wvalid(gpio_axi_wvalid),
        .s_axi_wready(gpio_axi_wready),
        .s_axi_bid(gpio_axi_bid),
        .s_axi_bresp(gpio_axi_bresp),
        .s_axi_bvalid(gpio_axi_bvalid),
        .s_axi_bready(gpio_axi_bready),
        .s_axi_arid(gpio_axi_arid),
        .s_axi_araddr(gpio_axi_araddr),
        .s_axi_arlen(gpio_axi_arlen),
        .s_axi_arsize(gpio_axi_arsize),
        .s_axi_arburst(gpio_axi_arburst),
        .s_axi_arprot(gpio_axi_arprot),
        .s_axi_arvalid(gpio_axi_arvalid),
        .s_axi_arready(gpio_axi_arready),
        .s_axi_rid(gpio_axi_rid),
        .s_axi_rdata(gpio_axi_rdata),
        .s_axi_rresp(gpio_axi_rresp),
        .s_axi_rlast(gpio_axi_rlast),
        .s_axi_rvalid(gpio_axi_rvalid),
        .s_axi_rready(gpio_axi_rready),
        .s_ahb_haddr(gpio_ahb_haddr),
        .s_ahb_hsize(gpio_ahb_hsize),
        .s_ahb_htrans(gpio_ahb_htrans),
        .s_ahb_hwrite(gpio_ahb_hwrite),
        .s_ahb_hprot(gpio_ahb_hprot),
        .s_ahb_hwdata(gpio_ahb_hwdata),
        .s_ahb_hstrb(gpio_ahb_hstrb),
        .s_ahb_hready(gpio_ahb_hready),
        .s_ahb_hreadyout(gpio_ahb_hreadyout),
        .s_ahb_hresp(gpio_ahb_hresp),
        .s_ahb_hrdata(gpio_ahb_hrdata),
        .gpio_pad(gpio_pad),
        .gpio_irq(gpio_irq)
    );
endmodule
