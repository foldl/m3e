`timescale 1ns/1ps

module tb_m3_soc_coherence;
    reg clk;
    reg reset_n;
    reg [15:0] irq;
    reg event_in;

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

    reg         cfg_i_read_error;
    reg  [3:0]  cfg_i_read_error_beat;
    reg         cfg_d_write_error;
    reg         cfg_d_read_error;
    reg  [3:0]  cfg_d_read_error_beat;

    wire        apb_psel;
    wire        apb_penable;
    wire        apb_pwrite;
    wire [31:0] apb_paddr;
    wire [31:0] apb_pwdata;
    wire [3:0]  apb_pstrb;
    wire        apb_pready;
    wire [31:0] apb_prdata;
    wire        apb_pslverr;

    wire        dbg_pready;
    wire [31:0] dbg_prdata;
    wire        dbg_pslverr;
    wire        sleep;
    wire        lockup;
    wire        fault;
    wire        core_halted;
    wire        instr_cacheable;
    wire        data_cacheable;
    wire        data_bufferable;
    wire        data_shareable;

    integer failures;
    integer cycles;
    integer instruction_invalidations;

    cortex_m3_soc dut (
        .clk(clk),
        .reset_n(reset_n),
        .irq(irq),
        .event_in(event_in),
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
        .uart_rxd(1'b1),
        .qspi_io_in(4'b0000),
        .dbg_psel(1'b0),
        .dbg_penable(1'b0),
        .dbg_pwrite(1'b0),
        .dbg_paddr(32'b0),
        .dbg_pwdata(32'b0),
        .dbg_pstrb(4'b0),
        .dbg_pready(dbg_pready),
        .dbg_prdata(dbg_prdata),
        .dbg_pslverr(dbg_pslverr),
        .swclk(1'b0),
        .swdio(),
        .tck(1'b0),
        .tms(1'b0),
        .tdi(1'b0),
        .tdo(),
        .dap_ap_busy(),
        .trace_ready(1'b1),
        .trace_valid(),
        .trace_kind(),
        .trace_pc(),
        .trace_address(),
        .trace_data(),
        .trace_exception(),
        .sleep(sleep),
        .lockup(lockup),
        .fault(fault),
        .core_halted(core_halted),
        .instr_cacheable(instr_cacheable),
        .data_cacheable(data_cacheable),
        .data_bufferable(data_bufferable),
        .data_shareable(data_shareable)
    );

    m3_axi_shared_memory_model #(
        .WAIT_CYCLES(1)
    ) shared_memory (
        .clk(clk),
        .reset_n(reset_n),
        .cfg_i_read_error(cfg_i_read_error),
        .cfg_i_read_error_beat(cfg_i_read_error_beat),
        .cfg_d_write_error(cfg_d_write_error),
        .cfg_d_read_error(cfg_d_read_error),
        .cfg_d_read_error_beat(cfg_d_read_error_beat),
        .i_s_awid(i_awid), .i_s_awaddr(i_awaddr),
        .i_s_awlen(i_awlen), .i_s_awsize(i_awsize),
        .i_s_awburst(i_awburst), .i_s_awprot(i_awprot),
        .i_s_awvalid(i_awvalid), .i_s_awready(i_awready),
        .i_s_wdata(i_wdata), .i_s_wstrb(i_wstrb),
        .i_s_wlast(i_wlast), .i_s_wvalid(i_wvalid),
        .i_s_wready(i_wready), .i_s_bid(i_bid),
        .i_s_bresp(i_bresp), .i_s_bvalid(i_bvalid),
        .i_s_bready(i_bready),
        .i_s_arid(i_arid), .i_s_araddr(i_araddr),
        .i_s_arlen(i_arlen), .i_s_arsize(i_arsize),
        .i_s_arburst(i_arburst), .i_s_arprot(i_arprot),
        .i_s_arvalid(i_arvalid), .i_s_arready(i_arready),
        .i_s_rid(i_rid), .i_s_rdata(i_rdata),
        .i_s_rresp(i_rresp), .i_s_rlast(i_rlast),
        .i_s_rvalid(i_rvalid), .i_s_rready(i_rready),
        .d_s_awid(d_awid), .d_s_awaddr(d_awaddr),
        .d_s_awlen(d_awlen), .d_s_awsize(d_awsize),
        .d_s_awburst(d_awburst), .d_s_awprot(d_awprot),
        .d_s_awvalid(d_awvalid), .d_s_awready(d_awready),
        .d_s_wdata(d_wdata), .d_s_wstrb(d_wstrb),
        .d_s_wlast(d_wlast), .d_s_wvalid(d_wvalid),
        .d_s_wready(d_wready), .d_s_bid(d_bid),
        .d_s_bresp(d_bresp), .d_s_bvalid(d_bvalid),
        .d_s_bready(d_bready),
        .d_s_arid(d_arid), .d_s_araddr(d_araddr),
        .d_s_arlen(d_arlen), .d_s_arsize(d_arsize),
        .d_s_arburst(d_arburst), .d_s_arprot(d_arprot),
        .d_s_arvalid(d_arvalid), .d_s_arready(d_arready),
        .d_s_rid(d_rid), .d_s_rdata(d_rdata),
        .d_s_rresp(d_rresp), .d_s_rlast(d_rlast),
        .d_s_rvalid(d_rvalid), .d_s_rready(d_rready)
    );

    m3_apb_test_reg peripheral (
        .clk(clk),
        .reset_n(reset_n),
        .psel(apb_psel),
        .penable(apb_penable),
        .pwrite(apb_pwrite),
        .paddr(apb_paddr),
        .pwdata(apb_pwdata),
        .pstrb(apb_pstrb),
        .pready(apb_pready),
        .prdata(apb_prdata),
        .pslverr(apb_pslverr)
    );

    always #5 clk = ~clk;

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        irq = 16'b0;
        event_in = 1'b0;
        cfg_i_read_error = 1'b0;
        cfg_i_read_error_beat = 4'b0;
        cfg_d_write_error = 1'b0;
        cfg_d_read_error = 1'b0;
        cfg_d_read_error_beat = 4'b0;
        cycles = 0;
        failures = 0;
        instruction_invalidations = 0;
        repeat (5) @(posedge clk);
        reset_n = 1'b1;
    end

    always @(posedge clk) begin
        if (reset_n && dut.instr_maint_ready)
            instruction_invalidations = instruction_invalidations + 1;
    end

    always @(negedge clk) begin
        if (reset_n) begin
            cycles = cycles + 1;
            if ($test$plusargs("TRACE") && dut.cpu.instruction_accept)
                $display("TRACE pc=%08h hw1=%04h r0=%08h r4=%08h r5=%08h r6=%08h r7=%08h",
                         dut.cpu.instruction_pc,
                         dut.cpu.instruction_hw1,
                         dut.cpu.regfile.r0_q,
                         dut.cpu.regfile.r4_q,
                         dut.cpu.regfile.r5_q,
                         dut.cpu.regfile.r6_q,
                         dut.cpu.regfile.r7_q);

            if (cycles == 2000) begin
                if (dut.cpu.regfile.r4_q !== 32'h0000_0001) begin
                    $display("FAIL: first call returned %08h, expected 00000001",
                             dut.cpu.regfile.r4_q);
                    failures = failures + 1;
                end
                if (dut.cpu.regfile.r6_q !== 32'h0000_0002) begin
                    $display("FAIL: patched call returned %08h, expected 00000002",
                             dut.cpu.regfile.r6_q);
                    failures = failures + 1;
                end
                if (dut.cpu.regfile.r7_q !== 32'h0000_005A) begin
                    $display("FAIL: program marker=%08h",
                             dut.cpu.regfile.r7_q);
                    failures = failures + 1;
                end
                if (dut.cpu.regfile.r8_q !== 32'h4770_0002) begin
                    $display("FAIL: patched data word=%08h, expected 47700002",
                             dut.cpu.regfile.r8_q);
                    failures = failures + 1;
                end
                if (instruction_invalidations == 0) begin
                    $display("FAIL: data write did not invalidate I-cache");
                    failures = failures + 1;
                end
                if (shared_memory.memory[32'h80] !== 8'h02 ||
                    shared_memory.memory[32'h81] !== 8'h00) begin
                    $display("FAIL: shared memory target bytes=%02h %02h",
                             shared_memory.memory[32'h80],
                             shared_memory.memory[32'h81]);
                    failures = failures + 1;
                end
                if (dut.g_instruction_cache.instruction_cache.hit_count == 0 ||
                    dut.g_data_cache.data_cache.hit_count == 0) begin
                    $display("FAIL: expected cache hits I=%0d D=%0d",
                             dut.g_instruction_cache.instruction_cache.hit_count,
                             dut.g_data_cache.data_cache.hit_count);
                    failures = failures + 1;
                end
                // Debug resets (AIRCR SYSRESETREQ/VECTRESET) do not assert
                // the board-level reset. Exercise that one-cycle processor
                // reset path and require both architectural caches to drop
                // every valid line before a DAP-updated image can execute.
                force dut.cpu.scs_processor_reset = 1'b1;
                #1;
                if (dut.g_instruction_cache.instruction_cache.valid_q !== 0) begin
                    $display("FAIL: processor reset retained I-cache lines");
                    failures = failures + 1;
                end
                if (dut.g_data_cache.data_cache.valid_q !== 0) begin
                    $display("FAIL: processor reset retained D-cache lines");
                    failures = failures + 1;
                end
                release dut.cpu.scs_processor_reset;
                if (!instr_cacheable || lockup || fault) begin
                    $display("FAIL: SoC status Icacheable=%b lockup=%b fault=%b",
                             instr_cacheable, lockup, fault);
                    failures = failures + 1;
                end
                if (failures == 0)
                    $display("PASS: shared-memory self-modifying-code coherence");
                else
                    $display("FAIL: SoC cache coherence (%0d failures)",
                             failures);
                $finish;
            end
        end
    end
endmodule
