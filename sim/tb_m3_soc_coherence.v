`timescale 1ns/1ps

module tb_m3_soc_coherence;
    reg clk;
    reg reset_n;
    reg [15:0] irq;
    reg event_in;

    wire [31:0] i_awaddr;
    wire [2:0]  i_awprot;
    wire        i_awvalid;
    wire        i_awready;
    wire [31:0] i_wdata;
    wire [3:0]  i_wstrb;
    wire        i_wvalid;
    wire        i_wready;
    wire [1:0]  i_bresp;
    wire        i_bvalid;
    wire        i_bready;
    wire [31:0] i_araddr;
    wire [2:0]  i_arprot;
    wire        i_arvalid;
    wire        i_arready;
    wire [31:0] i_rdata;
    wire [1:0]  i_rresp;
    wire        i_rvalid;
    wire        i_rready;

    wire [31:0] d_awaddr;
    wire [2:0]  d_awprot;
    wire        d_awvalid;
    wire        d_awready;
    wire [31:0] d_wdata;
    wire [3:0]  d_wstrb;
    wire        d_wvalid;
    wire        d_wready;
    wire [1:0]  d_bresp;
    wire        d_bvalid;
    wire        d_bready;
    wire [31:0] d_araddr;
    wire [2:0]  d_arprot;
    wire        d_arvalid;
    wire        d_arready;
    wire [31:0] d_rdata;
    wire [1:0]  d_rresp;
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

    integer failures;
    integer cycles;
    integer instruction_invalidations;

    cortex_m3_soc dut (
        .clk(clk),
        .reset_n(reset_n),
        .irq(irq),
        .event_in(event_in),
        .m_axi_i_awaddr(i_awaddr),
        .m_axi_i_awprot(i_awprot),
        .m_axi_i_awvalid(i_awvalid),
        .m_axi_i_awready(i_awready),
        .m_axi_i_wdata(i_wdata),
        .m_axi_i_wstrb(i_wstrb),
        .m_axi_i_wvalid(i_wvalid),
        .m_axi_i_wready(i_wready),
        .m_axi_i_bresp(i_bresp),
        .m_axi_i_bvalid(i_bvalid),
        .m_axi_i_bready(i_bready),
        .m_axi_i_araddr(i_araddr),
        .m_axi_i_arprot(i_arprot),
        .m_axi_i_arvalid(i_arvalid),
        .m_axi_i_arready(i_arready),
        .m_axi_i_rdata(i_rdata),
        .m_axi_i_rresp(i_rresp),
        .m_axi_i_rvalid(i_rvalid),
        .m_axi_i_rready(i_rready),
        .m_axi_d_awaddr(d_awaddr),
        .m_axi_d_awprot(d_awprot),
        .m_axi_d_awvalid(d_awvalid),
        .m_axi_d_awready(d_awready),
        .m_axi_d_wdata(d_wdata),
        .m_axi_d_wstrb(d_wstrb),
        .m_axi_d_wvalid(d_wvalid),
        .m_axi_d_wready(d_wready),
        .m_axi_d_bresp(d_bresp),
        .m_axi_d_bvalid(d_bvalid),
        .m_axi_d_bready(d_bready),
        .m_axi_d_araddr(d_araddr),
        .m_axi_d_arprot(d_arprot),
        .m_axi_d_arvalid(d_arvalid),
        .m_axi_d_arready(d_arready),
        .m_axi_d_rdata(d_rdata),
        .m_axi_d_rresp(d_rresp),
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
        .dbg_psel(1'b0),
        .dbg_penable(1'b0),
        .dbg_pwrite(1'b0),
        .dbg_paddr(32'b0),
        .dbg_pwdata(32'b0),
        .dbg_pstrb(4'b0),
        .dbg_pready(dbg_pready),
        .dbg_prdata(dbg_prdata),
        .dbg_pslverr(dbg_pslverr),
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
        .i_s_awaddr(i_awaddr), .i_s_awprot(i_awprot),
        .i_s_awvalid(i_awvalid), .i_s_awready(i_awready),
        .i_s_wdata(i_wdata), .i_s_wstrb(i_wstrb),
        .i_s_wvalid(i_wvalid), .i_s_wready(i_wready),
        .i_s_bresp(i_bresp), .i_s_bvalid(i_bvalid),
        .i_s_bready(i_bready),
        .i_s_araddr(i_araddr), .i_s_arprot(i_arprot),
        .i_s_arvalid(i_arvalid), .i_s_arready(i_arready),
        .i_s_rdata(i_rdata), .i_s_rresp(i_rresp),
        .i_s_rvalid(i_rvalid), .i_s_rready(i_rready),
        .d_s_awaddr(d_awaddr), .d_s_awprot(d_awprot),
        .d_s_awvalid(d_awvalid), .d_s_awready(d_awready),
        .d_s_wdata(d_wdata), .d_s_wstrb(d_wstrb),
        .d_s_wvalid(d_wvalid), .d_s_wready(d_wready),
        .d_s_bresp(d_bresp), .d_s_bvalid(d_bvalid),
        .d_s_bready(d_bready),
        .d_s_araddr(d_araddr), .d_s_arprot(d_arprot),
        .d_s_arvalid(d_arvalid), .d_s_arready(d_arready),
        .d_s_rdata(d_rdata), .d_s_rresp(d_rresp),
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
        cycles = 0;
        failures = 0;
        instruction_invalidations = 0;
        repeat (5) @(posedge clk);
        reset_n = 1'b1;
    end

    always @(posedge clk) begin
        if (reset_n && dut.invalidate_instr_line)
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
                if (dut.instruction_cache.hit_count == 0 ||
                    dut.data_cache.hit_count == 0) begin
                    $display("FAIL: expected cache hits I=%0d D=%0d",
                             dut.instruction_cache.hit_count,
                             dut.data_cache.hit_count);
                    failures = failures + 1;
                end
                if (!instr_cacheable || !data_cacheable ||
                    lockup || fault) begin
                    $display("FAIL: SoC status Icacheable=%b Dcacheable=%b lockup=%b fault=%b",
                             instr_cacheable, data_cacheable, lockup, fault);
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
