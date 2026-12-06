`timescale 1ns/1ps

module tb_m3_soc;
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
    reg         dbg_psel;
    reg         dbg_penable;
    reg         dbg_pwrite;
    reg  [31:0] dbg_paddr;
    reg  [31:0] dbg_pwdata;
    reg  [3:0]  dbg_pstrb;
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
        .dbg_psel(dbg_psel),
        .dbg_penable(dbg_penable),
        .dbg_pwrite(dbg_pwrite),
        .dbg_paddr(dbg_paddr),
        .dbg_pwdata(dbg_pwdata),
        .dbg_pstrb(dbg_pstrb),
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

    m3_axi_memory_model #(
        .WAIT_CYCLES(1)
    ) instruction_memory (
        .clk(clk),
        .reset_n(reset_n),
        .s_awaddr(i_awaddr), .s_awprot(i_awprot),
        .s_awvalid(i_awvalid), .s_awready(i_awready),
        .s_wdata(i_wdata), .s_wstrb(i_wstrb),
        .s_wvalid(i_wvalid), .s_wready(i_wready),
        .s_bresp(i_bresp), .s_bvalid(i_bvalid), .s_bready(i_bready),
        .s_araddr(i_araddr), .s_arprot(i_arprot),
        .s_arvalid(i_arvalid), .s_arready(i_arready),
        .s_rdata(i_rdata), .s_rresp(i_rresp),
        .s_rvalid(i_rvalid), .s_rready(i_rready)
    );

    m3_axi_memory_model #(
        .WAIT_CYCLES(1)
    ) data_memory (
        .clk(clk),
        .reset_n(reset_n),
        .s_awaddr(d_awaddr), .s_awprot(d_awprot),
        .s_awvalid(d_awvalid), .s_awready(d_awready),
        .s_wdata(d_wdata), .s_wstrb(d_wstrb),
        .s_wvalid(d_wvalid), .s_wready(d_wready),
        .s_bresp(d_bresp), .s_bvalid(d_bvalid), .s_bready(d_bready),
        .s_araddr(d_araddr), .s_arprot(d_arprot),
        .s_arvalid(d_arvalid), .s_arready(d_arready),
        .s_rdata(d_rdata), .s_rresp(d_rresp),
        .s_rvalid(d_rvalid), .s_rready(d_rready)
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

    task debug_apb_write;
        input [11:0] offset;
        input [31:0] data;
        begin
            @(negedge clk);
            dbg_psel = 1'b1;
            dbg_penable = 1'b0;
            dbg_pwrite = 1'b1;
            dbg_paddr = {20'b0, offset};
            dbg_pwdata = data;
            dbg_pstrb = 4'hF;
            @(negedge clk);
            dbg_penable = 1'b1;
            #1;
            if (!dbg_pready) begin
                $display("FAIL: debug APB write timed out offset=%03h",
                         offset);
                failures = failures + 1;
            end
            if (dbg_pslverr) begin
                $display("FAIL: debug APB write error offset=%03h", offset);
                failures = failures + 1;
            end
            @(negedge clk);
            dbg_psel = 1'b0;
            dbg_penable = 1'b0;
            dbg_pwrite = 1'b0;
            dbg_pstrb = 4'b0;
        end
    endtask

    task debug_apb_read;
        input [11:0] offset;
        output [31:0] data;
        output error;
        begin
            @(negedge clk);
            dbg_psel = 1'b1;
            dbg_penable = 1'b0;
            dbg_pwrite = 1'b0;
            dbg_paddr = {20'b0, offset};
            dbg_pwdata = 32'b0;
            dbg_pstrb = 4'b0;
            @(negedge clk);
            dbg_penable = 1'b1;
            #1;
            if (!dbg_pready) begin
                $display("FAIL: debug APB read timed out offset=%03h",
                         offset);
                failures = failures + 1;
            end
            data = dbg_prdata;
            error = dbg_pslverr;
            @(negedge clk);
            dbg_psel = 1'b0;
            dbg_penable = 1'b0;
        end
    endtask

    task verify_debug_apb;
        reg [31:0] value;
        reg        error;
        begin
            // A CoreDebug read through the SoC boundary must expose the
            // reset-status bit before any DHCSR read clears it.
            debug_apb_read(12'hDF0, value, error);
            if (error || !value[25]) begin
                $display("FAIL: SoC DHCSR reset read value=%08h err=%b",
                         value, error);
                failures = failures + 1;
            end

            // A write without DBGKEY must not enable debug.
            debug_apb_write(12'hDF0, 32'h0000_0001);
            debug_apb_read(12'hDF0, value, error);
            if (error || value[0]) begin
                $display("FAIL: SoC DHCSR accepted bad key value=%08h err=%b",
                         value, error);
                failures = failures + 1;
            end

            // Keyed C_DEBUGEN+C_MASKINTS exercises a real SoC-level write.
            debug_apb_write(12'hDF0, 32'hA05F_0009);
            debug_apb_read(12'hDF0, value, error);
            if (error || !value[0] || value[1] || !value[3]) begin
                $display("FAIL: SoC DHCSR write/read value=%08h err=%b",
                         value, error);
                failures = failures + 1;
            end

            // Leave halting debug enabled but clear interrupt masking.
            debug_apb_write(12'hDF0, 32'hA05F_0001);
            debug_apb_read(12'hDF0, value, error);
            if (error || !value[0] || value[3]) begin
                $display("FAIL: SoC DHCSR restore value=%08h err=%b",
                         value, error);
                failures = failures + 1;
            end
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        irq = 16'b0;
        event_in = 1'b0;
        dbg_psel = 1'b0;
        dbg_penable = 1'b0;
        dbg_pwrite = 1'b0;
        dbg_paddr = 32'b0;
        dbg_pwdata = 32'b0;
        dbg_pstrb = 4'b0;
        cycles = 0;
        failures = 0;
        repeat (5) @(posedge clk);
        reset_n = 1'b1;
        repeat (2) @(posedge clk);
        verify_debug_apb;
    end

    always @(negedge clk) begin
        if (reset_n) begin
            cycles = cycles + 1;
            if ($test$plusargs("TRACE"))
                $display("TRACE cyc=%0d pc=%08h state=%0d boot=%0d dreq=%b daddr=%08h dwe=%b dcache_state=%0d dmreq=%b dmaddr=%b daxi_state=%0d dAW=%b/%b dW=%b/%b dB=%b/%b fstate=%0d freqaddr=%08h irc=%08h ir=%b/%b imready=%b ifill=%08h iword=%0d ifword=%0d istate=%0d iAR=%b/%b addr=%08h iR=%b data=%08h dAR=%b/%b daddr=%08h dR=%b data=%08h apb=%b/%b@%08h lock=%b fault=%b",
                         cycles, dut.cpu.instruction_pc, dut.cpu.core_state_q,
                         dut.cpu.boot_phase_q,
                         dut.core_data_req, dut.core_data_addr, dut.core_data_we,
                         dut.data_cache.state_q, dut.data_mem_req,
                         dut.data_mem_addr, dut.data_axi.state_q,
                         d_awvalid, d_awready, d_wvalid, d_wready,
                         d_bvalid, d_bready,
                         dut.cpu.fetch_unit.state_q,
                         dut.cpu.fetch_unit.request_pc_q,
                         dut.core_instr_rdata, dut.core_instr_req,
                         dut.core_instr_ready, dut.instr_mem_ready,
                         dut.instruction_cache.fill_target_q,
                         dut.instruction_cache.response_word_q,
                         dut.instruction_cache.fill_word_q,
                         dut.instruction_cache.state_q,
                         i_arvalid, i_arready, i_araddr, i_rvalid, i_rdata,
                         d_arvalid, d_arready, d_araddr, d_rvalid, d_rdata,
                         apb_psel, apb_penable, apb_paddr,
                         lockup, fault);
            if ($test$plusargs("TRACE") && dut.cpu.instruction_accept)
                $display("TRACE instr pc=%08h hw1=%04h hw2=%04h op=%0d rd=%0d rn=%0d rm=%0d imm=%08h",
                         dut.cpu.instruction_pc, dut.cpu.instruction_hw1,
                         dut.cpu.instruction_hw2, dut.cpu.dec_op_group,
                         dut.cpu.dec_rd, dut.cpu.dec_rn, dut.cpu.dec_rm,
                         dut.cpu.dec_imm32);
            if ($test$plusargs("TRACE") && dut.core_instr_ready)
                $display("TRACE icache response=%08h word=%0d line1=%08h %08h %08h %08h line2=%08h %08h %08h %08h",
                         dut.core_instr_rdata,
                         dut.instruction_cache.response_word_q,
                         dut.instruction_cache.data_q[4],
                         dut.instruction_cache.data_q[5],
                         dut.instruction_cache.data_q[6],
                         dut.instruction_cache.data_q[7],
                         dut.instruction_cache.data_q[8],
                         dut.instruction_cache.data_q[9],
                         dut.instruction_cache.data_q[10],
                         dut.instruction_cache.data_q[11]);
            if (cycles == 1200) begin
                if (dut.cpu.regfile.r3_q !== 32'h1234_5679 ||
                    dut.cpu.regfile.r4_q !== 32'h1234_5679) begin
                    $display("FAIL: cached data R3=%08h R4=%08h",
                             dut.cpu.regfile.r3_q, dut.cpu.regfile.r4_q);
                    failures = failures + 1;
                end
                if (dut.cpu.regfile.r6_q !== 32'h0000_00A5 ||
                    peripheral.value_q !== 32'h0000_00A5) begin
                    $display("FAIL: APB transfer CPU=%08h peripheral=%08h",
                             dut.cpu.regfile.r6_q, peripheral.value_q);
                    failures = failures + 1;
                end
                if (dut.cpu.regfile.r7_q !== 32'h0000_0055) begin
                    $display("FAIL: program marker=%08h",
                             dut.cpu.regfile.r7_q);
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
                    $display("PASS: cached AXI/APB SoC with debug APB");
                else
                    $display("FAIL: cached AXI/APB SoC (%0d failures)",
                             failures);
                $finish;
            end
        end
    end
endmodule

