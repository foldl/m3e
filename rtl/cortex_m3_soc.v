`timescale 1ns/1ps

// M3E-2 educational Cortex-M3 SoC.
//
// The core retains its simple request/ready ports. This wrapper adds:
// - instruction and data caches;
// - independent AXI4-Lite masters for instruction and data memory;
// - an APB master for the external PPB/APB aperture; and
// - an APB debugger port connected to the halting-debug controller.
module cortex_m3_soc (
    input  wire        clk,
    input  wire        reset_n,

    input  wire [15:0] irq,
    input  wire        event_in,

    // Instruction AXI4-Lite master.
    output wire [31:0] m_axi_i_awaddr,
    output wire [2:0]  m_axi_i_awprot,
    output wire        m_axi_i_awvalid,
    input  wire        m_axi_i_awready,
    output wire [31:0] m_axi_i_wdata,
    output wire [3:0]  m_axi_i_wstrb,
    output wire        m_axi_i_wvalid,
    input  wire        m_axi_i_wready,
    input  wire [1:0]  m_axi_i_bresp,
    input  wire        m_axi_i_bvalid,
    output wire        m_axi_i_bready,
    output wire [31:0] m_axi_i_araddr,
    output wire [2:0]  m_axi_i_arprot,
    output wire        m_axi_i_arvalid,
    input  wire        m_axi_i_arready,
    input  wire [31:0] m_axi_i_rdata,
    input  wire [1:0]  m_axi_i_rresp,
    input  wire        m_axi_i_rvalid,
    output wire        m_axi_i_rready,

    // Data AXI4-Lite master.
    output wire [31:0] m_axi_d_awaddr,
    output wire [2:0]  m_axi_d_awprot,
    output wire        m_axi_d_awvalid,
    input  wire        m_axi_d_awready,
    output wire [31:0] m_axi_d_wdata,
    output wire [3:0]  m_axi_d_wstrb,
    output wire        m_axi_d_wvalid,
    input  wire        m_axi_d_wready,
    input  wire [1:0]  m_axi_d_bresp,
    input  wire        m_axi_d_bvalid,
    output wire        m_axi_d_bready,
    output wire [31:0] m_axi_d_araddr,
    output wire [2:0]  m_axi_d_arprot,
    output wire        m_axi_d_arvalid,
    input  wire        m_axi_d_arready,
    input  wire [31:0] m_axi_d_rdata,
    input  wire [1:0]  m_axi_d_rresp,
    input  wire        m_axi_d_rvalid,
    output wire        m_axi_d_rready,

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

    output wire        sleep,
    output wire        lockup,
    output wire        fault,
    output wire        core_halted,
    output wire        instr_cacheable,
    output wire        data_cacheable,
    output wire        data_bufferable,
    output wire        data_shareable
);
    wire        core_instr_req;
    wire [31:0] core_instr_addr;
    wire [31:0] core_instr_rdata;
    wire        core_instr_ready;
    wire        core_instr_error;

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

    wire [31:0] instr_mem_addr;
    wire        instr_mem_req;
    wire [31:0] instr_mem_rdata;
    wire        instr_mem_ready;
    wire        instr_mem_error;
    wire [31:0] instr_hit_count;
    wire [31:0] instr_miss_count;

    wire        invalidate_instr_line;
    wire [31:0] invalidate_instr_address;
    wire        data_write_completed;

    cortex_m3_core cpu (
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
        .sleep(sleep),
        .lockup(lockup),
        .fault(fault),
        .core_halted(core_halted),
        .core_retired(core_retired),
        .core_reg_ready(core_reg_ready),
        .core_reg_read_data(core_reg_read_data),
        .instr_cacheable(instr_cacheable),
        .data_cacheable(data_cacheable),
        .data_bufferable(data_bufferable),
        .data_shareable(data_shareable),
        .icache_enable(core_icache_enable),
        .dcache_enable(core_dcache_enable)
    );

    m3_debug_unit debug_unit (
        .clk(clk),
        .reset_n(reset_n),
        .paddr(dbg_paddr),
        .pwdata(dbg_pwdata),
        .psel(dbg_psel),
        .penable(dbg_penable),
        .pwrite(dbg_pwrite),
        .pstrb(dbg_pstrb),
        .pready(dbg_pready),
        .prdata(dbg_prdata),
        .pslverr(dbg_pslverr),
        .core_halted(core_halted),
        .core_lockup(lockup),
        .core_sleep(sleep),
        .core_retire(core_retired),
        .core_reg_ready(core_reg_ready),
        .core_reg_data(core_reg_read_data),
        .halt_request(debug_halt_request),
        .resume_request(debug_resume_request),
        .step_request(debug_step_request),
        .reg_access_valid(debug_reg_access_valid),
        .reg_access_write(debug_reg_access_write),
        .reg_selector(debug_reg_selector),
        .reg_write_data(debug_reg_write_data)
    );

    m3_instruction_cache instruction_cache (
        .clk(clk),
        .reset_n(reset_n),
        .cache_enable(core_icache_enable),
        .invalidate_all(1'b0),
        .invalidate_line_valid(invalidate_instr_line),
        .invalidate_line_address(invalidate_instr_address),
        .cpu_req(core_instr_req),
        .cpu_addr(core_instr_addr),
        .cpu_cacheable(instr_cacheable),
        .cpu_rdata(core_instr_rdata),
        .cpu_ready(core_instr_ready),
        .cpu_error(core_instr_error),
        .mem_req(instr_mem_req),
        .mem_addr(instr_mem_addr),
        .mem_rdata(instr_mem_rdata),
        .mem_ready(instr_mem_ready),
        .mem_error(instr_mem_error),
        .hit_count(instr_hit_count),
        .miss_count(instr_miss_count)
    );

    m3_axi4lite_master instruction_axi (
        .clk(clk),
        .reset_n(reset_n),
        .cpu_req(instr_mem_req),
        .cpu_addr(instr_mem_addr),
        .cpu_we(1'b0),
        .cpu_wdata(32'b0),
        .cpu_wstrb(4'b0),
        .cpu_rdata(instr_mem_rdata),
        .cpu_ready(instr_mem_ready),
        .cpu_error(instr_mem_error),
        .m_axi_awaddr(m_axi_i_awaddr),
        .m_axi_awprot(m_axi_i_awprot),
        .m_axi_awvalid(m_axi_i_awvalid),
        .m_axi_awready(m_axi_i_awready),
        .m_axi_wdata(m_axi_i_wdata),
        .m_axi_wstrb(m_axi_i_wstrb),
        .m_axi_wvalid(m_axi_i_wvalid),
        .m_axi_wready(m_axi_i_wready),
        .m_axi_bresp(m_axi_i_bresp),
        .m_axi_bvalid(m_axi_i_bvalid),
        .m_axi_bready(m_axi_i_bready),
        .m_axi_araddr(m_axi_i_araddr),
        .m_axi_arprot(m_axi_i_arprot),
        .m_axi_arvalid(m_axi_i_arvalid),
        .m_axi_arready(m_axi_i_arready),
        .m_axi_rdata(m_axi_i_rdata),
        .m_axi_rresp(m_axi_i_rresp),
        .m_axi_rvalid(m_axi_i_rvalid),
        .m_axi_rready(m_axi_i_rready)
    );

    wire [31:0] data_mem_addr;
    wire        data_mem_req;
    wire        data_mem_we;
    wire [31:0] data_mem_wdata;
    wire [3:0]  data_mem_wstrb;
    wire [31:0] data_mem_rdata;
    wire        data_mem_ready;
    wire        data_mem_error;
    wire [31:0] data_hit_count;
    wire [31:0] data_miss_count;

    wire data_is_apb =
        (core_data_addr[31:20] == 12'hE00) &&
        (core_data_addr[19:16] >= 4'h4);
    wire data_to_apb = data_mem_req && data_is_apb;
    wire data_to_axi = data_mem_req && !data_is_apb;

    // Only an external memory write can change instruction bytes. Peripheral
    // writes share the CPU data bus but must not invalidate unrelated lines.
    assign data_write_completed =
        core_data_req && core_data_we && core_data_ready &&
        !core_data_error && !data_is_apb;
    assign invalidate_instr_line = data_write_completed;
    assign invalidate_instr_address = core_data_addr;

    wire [31:0] data_axi_rdata;
    wire        data_axi_ready;
    wire        data_axi_error;
    wire [31:0] data_apb_rdata;
    wire        data_apb_ready;
    wire        data_apb_error;

    assign data_mem_rdata = data_is_apb ? data_apb_rdata : data_axi_rdata;
    assign data_mem_ready = data_is_apb ? data_apb_ready : data_axi_ready;
    assign data_mem_error = data_is_apb ? data_apb_error : data_axi_error;

    m3_data_cache data_cache (
        .clk(clk),
        .reset_n(reset_n),
        .cache_enable(core_dcache_enable),
        .invalidate_all(1'b0),
        .cpu_req(core_data_req),
        .cpu_addr(core_data_addr),
        .cpu_we(core_data_we),
        .cpu_wdata(core_data_wdata),
        .cpu_wstrb(core_data_wstrb),
        .cpu_cacheable(data_cacheable && !data_is_apb),
        .cpu_rdata(core_data_rdata),
        .cpu_ready(core_data_ready),
        .cpu_error(core_data_error),
        .mem_req(data_mem_req),
        .mem_addr(data_mem_addr),
        .mem_we(data_mem_we),
        .mem_wdata(data_mem_wdata),
        .mem_wstrb(data_mem_wstrb),
        .mem_rdata(data_mem_rdata),
        .mem_ready(data_mem_ready),
        .mem_error(data_mem_error),
        .hit_count(data_hit_count),
        .miss_count(data_miss_count)
    );

    m3_axi4lite_master data_axi (
        .clk(clk),
        .reset_n(reset_n),
        .cpu_req(data_to_axi),
        .cpu_addr(data_mem_addr),
        .cpu_we(data_mem_we),
        .cpu_wdata(data_mem_wdata),
        .cpu_wstrb(data_mem_wstrb),
        .cpu_rdata(data_axi_rdata),
        .cpu_ready(data_axi_ready),
        .cpu_error(data_axi_error),
        .m_axi_awaddr(m_axi_d_awaddr),
        .m_axi_awprot(m_axi_d_awprot),
        .m_axi_awvalid(m_axi_d_awvalid),
        .m_axi_awready(m_axi_d_awready),
        .m_axi_wdata(m_axi_d_wdata),
        .m_axi_wstrb(m_axi_d_wstrb),
        .m_axi_wvalid(m_axi_d_wvalid),
        .m_axi_wready(m_axi_d_wready),
        .m_axi_bresp(m_axi_d_bresp),
        .m_axi_bvalid(m_axi_d_bvalid),
        .m_axi_bready(m_axi_d_bready),
        .m_axi_araddr(m_axi_d_araddr),
        .m_axi_arprot(m_axi_d_arprot),
        .m_axi_arvalid(m_axi_d_arvalid),
        .m_axi_arready(m_axi_d_arready),
        .m_axi_rdata(m_axi_d_rdata),
        .m_axi_rresp(m_axi_d_rresp),
        .m_axi_rvalid(m_axi_d_rvalid),
        .m_axi_rready(m_axi_d_rready)
    );

    m3_apb_bridge peripheral_apb (
        .clk(clk),
        .reset_n(reset_n),
        .cpu_req(data_to_apb),
        .cpu_addr(data_mem_addr),
        .cpu_we(data_mem_we),
        .cpu_wdata(data_mem_wdata),
        .cpu_wstrb(data_mem_wstrb),
        .cpu_rdata(data_apb_rdata),
        .cpu_ready(data_apb_ready),
        .cpu_error(data_apb_error),
        .m_apb_psel(m_apb_psel),
        .m_apb_penable(m_apb_penable),
        .m_apb_pwrite(m_apb_pwrite),
        .m_apb_paddr(m_apb_paddr),
        .m_apb_pwdata(m_apb_pwdata),
        .m_apb_pstrb(m_apb_pstrb),
        .m_apb_pready(m_apb_pready),
        .m_apb_prdata(m_apb_prdata),
        .m_apb_pslverr(m_apb_pslverr)
    );
endmodule

