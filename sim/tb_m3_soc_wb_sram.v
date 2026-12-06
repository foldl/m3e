`timescale 1ns/1ps

// Focused SoC cache-policy and coherence integration test.
//
// The core-side request nets are forced so the test can deterministically
// observe one cache operation at a time without adding test-only SoC ports.
// It proves:
// - an SRAM write hit remains dirty and does not update memory immediately;
// - ordered clean-then-invalidate performs the writeback before I-cache
//   invalidation;
// - a Code-region write-through update remains visible to a later fetch; and
// - an APB-aperture write does not start the coherence sequence.
module tb_m3_soc_wb_sram;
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

    reg         cfg_i_read_error;
    reg  [3:0]  cfg_i_read_error_beat;
    reg         cfg_d_write_error;
    reg         cfg_d_read_error;
    reg  [3:0]  cfg_d_read_error_beat;

    integer failures;
    integer timeout;
    integer coherence_starts;
    integer data_clean_completions;
    integer instr_invalidate_completions;
    integer last_coherence_event;
    integer code_maint_requests;
    reg [31:0] read_data;
    reg        access_error;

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

    task init_memory_line;
        input [31:0] address;
        input [31:0] word0;
        input [31:0] word1;
        input [31:0] word2;
        input [31:0] word3;
        begin
            shared_memory.write_byte_sim(address + 0, word0[7:0]);
            shared_memory.write_byte_sim(address + 1, word0[15:8]);
            shared_memory.write_byte_sim(address + 2, word0[23:16]);
            shared_memory.write_byte_sim(address + 3, word0[31:24]);
            shared_memory.write_byte_sim(address + 4, word1[7:0]);
            shared_memory.write_byte_sim(address + 5, word1[15:8]);
            shared_memory.write_byte_sim(address + 6, word1[23:16]);
            shared_memory.write_byte_sim(address + 7, word1[31:24]);
            shared_memory.write_byte_sim(address + 8, word2[7:0]);
            shared_memory.write_byte_sim(address + 9, word2[15:8]);
            shared_memory.write_byte_sim(address + 10, word2[23:16]);
            shared_memory.write_byte_sim(address + 11, word2[31:24]);
            shared_memory.write_byte_sim(address + 12, word3[7:0]);
            shared_memory.write_byte_sim(address + 13, word3[15:8]);
            shared_memory.write_byte_sim(address + 14, word3[23:16]);
            shared_memory.write_byte_sim(address + 15, word3[31:24]);
        end
    endtask

    task instr_access;
        input [31:0] address;
        output [31:0] data;
        output error;
        begin
            force dut.core_instr_req = 1'b1;
            force dut.core_instr_addr = address;
            timeout = 0;
            @(negedge clk);
            while (!dut.instr_cache_ready && !dut.instr_cache_error &&
                   (timeout < 500)) begin
                @(negedge clk);
                timeout = timeout + 1;
            end
            data = dut.instr_cpu_rdata;
            error = dut.instr_cache_error;
            if (timeout >= 500) begin
                $display("FAIL: instruction cache access timeout %08h",
                         address);
                failures = failures + 1;
            end
            @(negedge clk);
            force dut.core_instr_req = 1'b0;
            @(negedge clk);
        end
    endtask

    task data_access;
        input [31:0] address;
        input write_enable;
        input [31:0] write_data;
        input [3:0] write_strobes;
        output [31:0] data;
        output error;
        begin
            force dut.core_data_req = 1'b1;
            force dut.core_data_addr = address;
            force dut.core_data_we = write_enable;
            force dut.core_data_wdata = write_data;
            force dut.core_data_wstrb = write_strobes;
            timeout = 0;
            @(negedge clk);
            while (!dut.data_cache_ready && !dut.data_cache_error &&
                   (timeout < 500)) begin
                @(negedge clk);
                timeout = timeout + 1;
            end
            data = dut.data_cpu_rdata;
            error = dut.data_cache_error;
            if (timeout >= 500) begin
                $display("FAIL: data cache access timeout %08h", address);
                failures = failures + 1;
            end
            if ($test$plusargs("TRACE"))
                $display("TRACE data addr=%08h we=%b ready=%b err=%b policy=%b cacheable=%b dcstate=%0d dirty=%b active=%b",
                         address, write_enable, dut.data_cache_ready,
                         dut.data_cache_error, dut.data_write_policy,
                         dut.data_cacheable, dut.g_data_cache.data_cache.state_q,
                         |dut.g_data_cache.data_cache.dirty_q,
                         dut.coherence_active_q);
            @(negedge clk);
            force dut.core_data_req = 1'b0;
            @(negedge clk);
        end
    endtask

    task wait_for_coherence;
        begin
            timeout = 0;
            while (dut.coherence_active_q && (timeout < 500)) begin
                @(negedge clk);
                timeout = timeout + 1;
            end
            if (timeout >= 500) begin
                $display("FAIL: coherence sequence timeout");
                failures = failures + 1;
            end
            repeat (2) @(negedge clk);
        end
    endtask

    task check_axi_burst_boundary;
        input [31:0] address;
        input [3:0]  length;
        input [2:0]  size;
        input [1:0]  kind;
        input [0:0]  id;
        input [255:0] label;
        reg [31:0] burst_bytes;
        begin
            burst_bytes = ({28'b0, length} + 32'd1) * 32'd4;
            if ((id != 1'b0) || (address[1:0] != 2'b00) ||
                (length > 4'd3) || (size != 3'b010) || (kind != 2'b01) ||
                (({20'b0, address[11:0]} + burst_bytes) > 32'd4096)) begin
                $display("FAIL: %0s AXI burst boundary/attributes addr=%08h len=%0d size=%0d burst=%0d id=%0d",
                         label, address, length, size, kind, id);
                failures = failures + 1;
            end
        end
    endtask

    always @(posedge clk) begin
        if (reset_n) begin
            if (i_awvalid && i_awready)
                check_axi_burst_boundary(
                    i_awaddr, i_awlen, i_awsize, i_awburst,
                    i_awid, "I/AW");
            if (i_arvalid && i_arready)
                check_axi_burst_boundary(
                    i_araddr, i_arlen, i_arsize, i_arburst,
                    i_arid, "I/AR");
            if (d_awvalid && d_awready)
                check_axi_burst_boundary(
                    d_awaddr, d_awlen, d_awsize, d_awburst,
                    d_awid, "D/AW");
            if (d_arvalid && d_arready)
                check_axi_burst_boundary(
                    d_araddr, d_arlen, d_arsize, d_arburst,
                    d_arid, "D/AR");

            if (dut.coherence_active_q &&
                (dut.core_instr_ready || dut.core_data_ready)) begin
                $display("FAIL: CPU cache response escaped coherence pause");
                failures = failures + 1;
            end
            if (dut.coherence_active_q && !last_coherence_event)
                last_coherence_event = 1;
            if (dut.data_maint_req_q && dut.data_maint_ready) begin
                data_clean_completions = data_clean_completions + 1;
                last_coherence_event = 2;
            end
            if (dut.instr_maint_req_q && dut.instr_maint_ready) begin
                instr_invalidate_completions =
                    instr_invalidate_completions + 1;
                last_coherence_event = 3;
            end
        end
    end

    always @(posedge dut.coherence_active_q) begin
        if (reset_n)
            coherence_starts = coherence_starts + 1;
    end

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
        failures = 0;
        timeout = 0;
        coherence_starts = 0;
        data_clean_completions = 0;
        instr_invalidate_completions = 0;
        last_coherence_event = 0;
        code_maint_requests = 0;
        read_data = 32'b0;
        access_error = 1'b0;

        repeat (5) @(posedge clk);
        reset_n = 1'b1;
        repeat (3) @(negedge clk);

        force dut.core_icache_enable = 1'b1;
        force dut.core_dcache_enable = 1'b1;
        force dut.instr_cacheable = 1'b1;
        force dut.data_cacheable = 1'b1;
        force dut.data_bufferable = 1'b1;
        force dut.data_shareable = 1'b0;
        force dut.core_instr_req = 1'b0;
        force dut.core_instr_addr = 32'b0;
        force dut.core_data_req = 1'b0;
        force dut.core_data_addr = 32'b0;
        force dut.core_data_we = 1'b0;
        force dut.core_data_wdata = 32'b0;
        force dut.core_data_wstrb = 4'b0;

        init_memory_line(32'h0000_0080,
                         32'h1122_3344, 32'h5566_7788,
                         32'h99AA_BBCC, 32'hDDEE_FF00);
        init_memory_line(32'h2000_0000,
                         32'hA000_0000, 32'hA000_0001,
                         32'hA000_0002, 32'hA000_0003);
        init_memory_line(32'h2000_0100,
                         32'hB000_0000, 32'hB000_0001,
                         32'hB000_0002, 32'hB000_0003);

        // Fill and then hit the SRAM line. The write hit must dirty the cache
        // without changing backing memory or starting an AXI write.
        data_access(32'h2000_0000, 1'b0, 32'b0, 4'b0,
                    read_data, access_error);
        if (access_error || (read_data !== 32'hA000_0000)) begin
            $display("FAIL: SRAM cold fill data=%08h error=%b",
                     read_data, access_error);
            failures = failures + 1;
        end

        data_access(32'h2000_0000, 1'b1,
                    32'hCAFE_BABE, 4'b1111,
                    read_data, access_error);
        if (access_error) begin
            $display("FAIL: SRAM write-back write hit error");
            failures = failures + 1;
        end
        if (!(|dut.g_data_cache.data_cache.dirty_q)) begin
            $display("FAIL: SRAM write hit did not leave a dirty line");
            failures = failures + 1;
        end
        if ($test$plusargs("TRACE"))
            $display("TRACE SRAM pre-clean bytes=%02h %02h %02h %02h active=%b dirty=%b",
                     shared_memory.memory[32'h0000_0000],
                     shared_memory.memory[32'h0000_0001],
                     shared_memory.memory[32'h0000_0002],
                     shared_memory.memory[32'h0000_0003],
                     dut.coherence_active_q,
                     |dut.g_data_cache.data_cache.dirty_q);
        if ((shared_memory.memory[32'h0000_0000] !== 8'h00) ||
            (shared_memory.memory[32'h0000_0001] !== 8'h00) ||
            (shared_memory.memory[32'h0000_0002] !== 8'h00) ||
            (shared_memory.memory[32'h0000_0003] !== 8'hA0)) begin
            $display("FAIL: SRAM write hit updated memory before clean");
            failures = failures + 1;
        end

        wait_for_coherence;
        if (shared_memory.memory[32'h0000_0000] !== 8'hBE ||
            shared_memory.memory[32'h0000_0001] !== 8'hBA ||
            shared_memory.memory[32'h0000_0002] !== 8'hFE ||
            shared_memory.memory[32'h0000_0003] !== 8'hCA) begin
            $display("FAIL: SRAM clean did not write back CAFEBABE");
            failures = failures + 1;
        end
        if (|dut.g_data_cache.data_cache.dirty_q) begin
            $display("FAIL: SRAM line remained dirty after clean");
            failures = failures + 1;
        end
        if ((data_clean_completions != 1) ||
            (instr_invalidate_completions != 1) ||
            (last_coherence_event != 3)) begin
            $display("FAIL: SRAM coherence order clean=%0d invalidate=%0d last=%0d",
                     data_clean_completions,
                     instr_invalidate_completions,
                     last_coherence_event);
            failures = failures + 1;
        end

        // Populate the I-cache and the D-cache for a Code-region line, then
        // perform a write-through update through the data path.
        force dut.data_bufferable = 1'b0;
        instr_access(32'h0000_0080, read_data, access_error);
        if (access_error || (read_data !== 32'h1122_3344)) begin
            $display("FAIL: Code instruction fill data=%08h error=%b",
                     read_data, access_error);
            failures = failures + 1;
        end
        data_access(32'h0000_0080, 1'b0, 32'b0, 4'b0,
                    read_data, access_error);
        if (access_error || (read_data !== 32'h1122_3344)) begin
            $display("FAIL: Code data fill data=%08h error=%b",
                     read_data, access_error);
            failures = failures + 1;
        end
        data_access(32'h0000_0080, 1'b1,
                    32'hCAFE_0080, 4'b1111,
                    read_data, access_error);
        if (access_error) begin
            $display("FAIL: Code write-through update error");
            failures = failures + 1;
        end
        wait_for_coherence;
        if ((shared_memory.memory[32'h0000_0080] !== 8'h80) ||
            (shared_memory.memory[32'h0000_0081] !== 8'h00) ||
            (shared_memory.memory[32'h0000_0082] !== 8'hFE) ||
            (shared_memory.memory[32'h0000_0083] !== 8'hCA)) begin
            $display("FAIL: Code write-through did not update memory");
            failures = failures + 1;
        end
        if (instr_invalidate_completions != 2) begin
            $display("FAIL: Code write did not invalidate I-cache count=%0d",
                     instr_invalidate_completions);
            failures = failures + 1;
        end
        instr_access(32'h0000_0080, read_data, access_error);
        if (access_error || (read_data !== 32'hCAFE_0080)) begin
            $display("FAIL: instruction refetch observed stale data=%08h error=%b",
                     read_data, access_error);
            failures = failures + 1;
        end

        // An explicit C=1/B=0 MPU region inside SRAM must remain WT. This
        // guards against address-only policy overrides.
        init_memory_line(32'h2000_0200,
                         32'hC000_0000, 32'hC000_0001,
                         32'hC000_0002, 32'hC000_0003);
        data_access(32'h2000_0200, 1'b0, 32'b0, 4'b0,
                    read_data, access_error);
        data_access(32'h2000_0200, 1'b1,
                    32'h55AA_0200, 4'b1111,
                    read_data, access_error);
        if (access_error ||
            (shared_memory.memory[32'h0000_0200] !== 8'h00) ||
            (shared_memory.memory[32'h0000_0201] !== 8'h02) ||
            (shared_memory.memory[32'h0000_0202] !== 8'hAA) ||
            (shared_memory.memory[32'h0000_0203] !== 8'h55)) begin
            $display("FAIL: explicit SRAM WT did not update memory immediately");
            failures = failures + 1;
        end
        wait_for_coherence;
        if (|dut.g_data_cache.data_cache.dirty_q) begin
            $display("FAIL: explicit SRAM WT region left dirty data");
            failures = failures + 1;
        end

        // An APB write uses the burst adapter with a one-beat request and does
        // not participate in data/instruction cache coherence.
        code_maint_requests = instr_invalidate_completions;
        data_access(32'hE004_0000, 1'b1,
                    32'h0000_00A5, 4'b1111,
                    read_data, access_error);
        if (access_error || (peripheral.value_q !== 32'h0000_00A5)) begin
            $display("FAIL: APB write value=%08h error=%b",
                     peripheral.value_q, access_error);
            failures = failures + 1;
        end
        repeat (8) @(negedge clk);
        if (instr_invalidate_completions != code_maint_requests) begin
            $display("FAIL: APB write triggered I-cache coherence");
            failures = failures + 1;
        end

        // A mid-burst data fill error must propagate through the full AXI
        // master and leave no partially valid cache line.
        cfg_d_read_error = 1'b1;
        cfg_d_read_error_beat = 4'd1;
        data_access(32'h2000_0100, 1'b0, 32'b0, 4'b0,
                    read_data, access_error);
        if (!access_error) begin
            $display("FAIL: mid-burst SRAM fill error was not propagated");
            failures = failures + 1;
        end
        cfg_d_read_error = 1'b0;
        cfg_d_read_error_beat = 4'b0;
        data_access(32'h2000_0100, 1'b0, 32'b0, 4'b0,
                    read_data, access_error);
        if (access_error || (read_data !== 32'hB000_0000)) begin
            $display("FAIL: SRAM fill retry after mid-burst error data=%08h error=%b",
                     read_data, access_error);
            failures = failures + 1;
        end

        if (failures == 0)
            $display("PASS: WB SRAM and Code self-modifying-code integration");
        else
            $display("FAIL: WB SRAM integration (%0d failures)", failures);
        $finish;
    end
endmodule
