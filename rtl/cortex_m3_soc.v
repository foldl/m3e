`timescale 1ns/1ps

// M3E-3 educational Cortex-M3 SoC integration.
//
// The core retains its simple request/ready ports. This wrapper adds:
// - independent full AXI4 burst masters for the instruction and data paths;
// - associative write-back/write-through data caching with 16-byte lines;
// - an APB burst adapter for the external peripheral aperture; and
// - ordered self-modifying-code maintenance and an APB debugger port.
module cortex_m3_soc (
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

    // Physical SWD/JTAG debug transport.
    input  wire        swclk,
    inout  wire        swdio,
    input  wire        tck,
    input  wire        tms,
    input  wire        tdi,
    output wire        tdo,
    output wire        dap_ap_busy,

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

    wire        dap_owns_debug_apb = dap_apb_psel;
    wire        debug_apb_psel =
        dap_owns_debug_apb ? dap_apb_psel : dbg_psel;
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
        !debug_scs_target;

    assign dap_apb_pready = debug_apb_pready;
    assign dap_apb_prdata = debug_apb_prdata;
    assign dap_apb_pslverr = debug_apb_pslverr;

    wire        core_debug_ppb_pready;
    wire [31:0] core_debug_ppb_prdata;
    wire        core_debug_ppb_pslverr;

    assign debug_apb_pready =
        debug_apb_unmapped
        ? (debug_apb_psel && debug_apb_penable)
        : debug_coredebug_target
          ? debug_unit_pready
          : core_debug_ppb_pready;
    assign debug_apb_prdata =
        debug_coredebug_target ? debug_unit_prdata :
                                 core_debug_ppb_prdata;
    assign debug_apb_pslverr =
        (debug_apb_unmapped &&
         debug_apb_psel && debug_apb_penable) ||
        (debug_coredebug_target && debug_unit_pslverr) ||
        ((debug_system_target || debug_scs_target) &&
         core_debug_ppb_pslverr);

    assign dbg_pready = dap_owns_debug_apb ? 1'b0 : debug_apb_pready;
    assign dbg_prdata = dap_owns_debug_apb ? 32'b0 : debug_apb_prdata;
    assign dbg_pslverr = dap_owns_debug_apb ? 1'b0 : debug_apb_pslverr;

    wire [31:0] instr_hit_count;
    wire [31:0] instr_miss_count;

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

    wire [31:0] data_hit_count;
    wire [31:0] data_miss_count;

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

    wire [127:0] data_axi_rdata;
    wire        data_axi_ready;
    wire        data_axi_error;
    wire [127:0] data_apb_rdata;
    wire        data_apb_ready;
    wire        data_apb_error;

    // Coherence control holds every CPU-side cache request while the updated
    // data line is ordered against the instruction cache. The triggering data
    // write itself is allowed to complete.
    reg         coherence_active_q;
    reg  [2:0]  coherence_state_q;
    reg  [31:0] coherence_addr_q;
    reg         data_maint_req_q;
    reg         instr_maint_req_q;

    localparam [2:0] COHERENCE_IDLE       = 3'd0;
    localparam [2:0] COHERENCE_DATA_CLEAN = 3'd1;
    localparam [2:0] COHERENCE_I_INVALID  = 3'd2;
    localparam [1:0] MAINT_CLEAN          = 2'b00;
    localparam [1:0] MAINT_INVALIDATE     = 2'b01;

    wire data_request_is_apb =
        (core_data_addr[31:20] == 12'hE00) &&
        (core_data_addr[19:16] >= 4'h4);
    wire data_mem_is_apb =
        (data_burst_addr[31:20] == 12'hE00) &&
        (data_burst_addr[19:16] >= 4'h4);
    wire data_to_apb = data_burst_req && data_mem_is_apb;
    wire data_to_axi = data_burst_req && !data_mem_is_apb;

    // Use the final architectural attributes from the MPU/default map. This
    // preserves explicit C=1/B=0 write-through regions even when their
    // address lies in a RAM range whose default policy is write-back.
    wire data_write_policy =
        !data_request_is_apb &&
        data_cacheable && data_bufferable;

    wire data_write_completed =
        core_data_req && core_data_we &&
        data_cache_ready && !data_cache_error &&
        !data_request_is_apb;
    wire coherence_gate =
        coherence_active_q || data_write_completed;

    wire instr_cpu_req = core_instr_req && !coherence_gate;
    wire data_cpu_req = core_data_req && !coherence_active_q;

    assign core_instr_rdata = instr_cpu_rdata;
    assign core_instr_ready = instr_cache_ready && !coherence_gate;
    assign core_instr_error = instr_cache_error && !coherence_gate;
    assign core_data_rdata = data_cpu_rdata;
    assign core_data_ready = data_cache_ready && !coherence_active_q;
    assign core_data_error = data_cache_error && !coherence_active_q;

    assign data_burst_rdata =
        data_mem_is_apb ? data_apb_rdata : data_axi_rdata;
    assign data_burst_ready =
        data_mem_is_apb ? data_apb_ready : data_axi_ready;
    assign data_burst_error =
        data_mem_is_apb ? data_apb_error : data_axi_error;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            coherence_active_q <= 1'b0;
            coherence_state_q  <= COHERENCE_IDLE;
            coherence_addr_q   <= 32'b0;
            data_maint_req_q   <= 1'b0;
            instr_maint_req_q  <= 1'b0;
        end else begin
            case (coherence_state_q)
                COHERENCE_IDLE: begin
                    if (data_write_completed) begin
                        coherence_active_q <= 1'b1;
                        coherence_addr_q   <= core_data_addr;
                        if (data_write_policy) begin
                            data_maint_req_q  <= 1'b1;
                            coherence_state_q <= COHERENCE_DATA_CLEAN;
                        end else begin
                            instr_maint_req_q <= 1'b1;
                            coherence_state_q <= COHERENCE_I_INVALID;
                        end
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
                        coherence_active_q <= 1'b0;
                        coherence_state_q  <= COHERENCE_IDLE;
                    end
                end

                default: begin
                    data_maint_req_q   <= 1'b0;
                    instr_maint_req_q  <= 1'b0;
                    coherence_active_q <= 1'b0;
                    coherence_state_q  <= COHERENCE_IDLE;
                end
            endcase
        end
    end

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
        .debug_enable(debug_enable),
        .debug_trace_enable(debug_trace_enable),
        .debug_vector_catch(debug_vector_catch),
        .debug_ppb_psel(debug_apb_psel &&
                        (debug_system_target || debug_scs_target)),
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
        .ap_busy(dap_ap_busy)
    );

    m3_instruction_cache instruction_cache (
        .clk(clk),
        .reset_n(reset_n),
        .cache_enable(core_icache_enable),
        .maint_req(instr_maint_req_q),
        .maint_op(MAINT_INVALIDATE),
        .maint_all(1'b0),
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
        .hit_count(instr_hit_count),
        .miss_count(instr_miss_count)
    );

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

    m3_data_cache data_cache (
        .clk(clk),
        .reset_n(reset_n),
        .cache_enable(core_dcache_enable),
        .write_policy(data_write_policy),
        .maint_req(data_maint_req_q),
        .maint_op(MAINT_CLEAN),
        .maint_all(1'b0),
        .maint_addr(coherence_addr_q),
        .maint_ready(data_maint_ready),
        .maint_error(data_maint_error),
        .cpu_req(data_cpu_req),
        .cpu_addr(core_data_addr),
        .cpu_we(core_data_we),
        .cpu_wdata(core_data_wdata),
        .cpu_wstrb(core_data_wstrb),
        .cpu_cacheable(data_cacheable && !data_request_is_apb),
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
        .hit_count(data_hit_count),
        .miss_count(data_miss_count)
    );

    m3_axi4_burst_master data_axi (
        .clk(clk),
        .reset_n(reset_n),
        .burst_req(data_to_axi),
        .burst_addr(data_burst_addr),
        .burst_we(data_burst_we),
        .burst_len(data_burst_len),
        .burst_wdata(data_burst_wdata),
        .burst_wstrb(data_burst_wstrb),
        .burst_rdata(data_axi_rdata),
        .burst_ready(data_axi_ready),
        .burst_error(data_axi_error),
        .m_axi_awid(m_axi_d_awid),
        .m_axi_awaddr(m_axi_d_awaddr),
        .m_axi_awlen(m_axi_d_awlen),
        .m_axi_awsize(m_axi_d_awsize),
        .m_axi_awburst(m_axi_d_awburst),
        .m_axi_awprot(m_axi_d_awprot),
        .m_axi_awvalid(m_axi_d_awvalid),
        .m_axi_awready(m_axi_d_awready),
        .m_axi_wdata(m_axi_d_wdata),
        .m_axi_wstrb(m_axi_d_wstrb),
        .m_axi_wlast(m_axi_d_wlast),
        .m_axi_wvalid(m_axi_d_wvalid),
        .m_axi_wready(m_axi_d_wready),
        .m_axi_bid(m_axi_d_bid),
        .m_axi_bresp(m_axi_d_bresp),
        .m_axi_bvalid(m_axi_d_bvalid),
        .m_axi_bready(m_axi_d_bready),
        .m_axi_arid(m_axi_d_arid),
        .m_axi_araddr(m_axi_d_araddr),
        .m_axi_arlen(m_axi_d_arlen),
        .m_axi_arsize(m_axi_d_arsize),
        .m_axi_arburst(m_axi_d_arburst),
        .m_axi_arprot(m_axi_d_arprot),
        .m_axi_arvalid(m_axi_d_arvalid),
        .m_axi_arready(m_axi_d_arready),
        .m_axi_rid(m_axi_d_rid),
        .m_axi_rdata(m_axi_d_rdata),
        .m_axi_rresp(m_axi_d_rresp),
        .m_axi_rlast(m_axi_d_rlast),
        .m_axi_rvalid(m_axi_d_rvalid),
        .m_axi_rready(m_axi_d_rready)
    );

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
