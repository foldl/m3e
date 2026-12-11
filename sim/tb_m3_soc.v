`timescale 1ns/1ps

module tb_m3_soc;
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
    reg         dbg_psel;
    reg         dbg_penable;
    reg         dbg_pwrite;
    reg  [31:0] dbg_paddr;
    reg  [31:0] dbg_pwdata;
    reg  [3:0]  dbg_pstrb;
    reg         swclk;
    wire        swdio;
    reg         swdio_oe;
    reg         swdio_drive;
    reg         tck;
    reg         tms;
    reg         tdi;
    wire        tdo;
    wire        dap_ap_busy;
    wire        sleep;
    wire        lockup;
    wire        fault;
    wire        core_halted;
    wire        instr_cacheable;
    wire        data_cacheable;
    wire        data_bufferable;
    wire        data_shareable;
    reg         trace_ready;
    wire        trace_valid;
    wire [2:0]  trace_kind;
    wire [31:0] trace_pc;
    wire [31:0] trace_address;
    wire [31:0] trace_data;
    wire [8:0]  trace_exception;

    integer failures;
    integer cycles;
    integer trace_packet_count;
    reg     dap_test_done;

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
        .instr_cacheable(instr_cacheable),
        .data_cacheable(data_cacheable),
        .data_bufferable(data_bufferable),
        .data_shareable(data_shareable)
    );

    assign swdio = swdio_oe ? swdio_drive : 1'bz;
    pullup (swdio);

    `include "m3_swd_host_model.vh"
    `include "m3_jtag_host_model.vh"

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

            // Enable the compact trace boundary for the running program.
            debug_apb_write(12'hDFC, 32'h0100_0000);
            debug_apb_read(12'hDFC, value, error);
            if (error || !value[24]) begin
                $display("FAIL: SoC DEMCR TRCENA value=%08h err=%b",
                         value, error);
                failures = failures + 1;
            end
        end
    endtask

    task wait_for_dap_idle;
        integer spin;
        begin
            spin = 0;
            while (dap_ap_busy && spin < 40) begin
                swd_idle(1);
                spin = spin + 1;
            end
            if (dap_ap_busy) begin
                $display("FAIL: SoC DAP AP remained busy");
                failures = failures + 1;
            end
        end
    endtask

    task verify_swd_dap;
        reg [31:0] value;
        reg [2:0] ack;
        integer spin;
        begin
            swd_line_reset_no_delimiter;
            swd_jtag_to_swd;
            swd_line_reset;
            swd_dp_read(2'd0, value, ack);
            if (ack !== 3'b001 || value !== 32'h2BA0_1477) begin
                $display("FAIL: SoC SWD DPIDR value=%08h ack=%b",
                         value, ack);
                failures = failures + 1;
            end

            // TAR = CoreDebug DHCSR.
            swd_ap_write(2'd1, 32'hE000_EDF0, ack);
            if (ack !== 3'b001) begin
                $display("FAIL: SoC DAP TAR write ACK=%b", ack);
                failures = failures + 1;
            end
            wait_for_dap_idle;

            // Halt the core through the physical SWD MEM-AP path.
            swd_ap_write(2'd3, 32'hA05F_0003, ack);
            if (ack !== 3'b001) begin
                $display("FAIL: SoC DAP HALT write ACK=%b", ack);
                failures = failures + 1;
            end
            wait_for_dap_idle;

            value = 32'b0;
            spin = 0;
            while (!value[17] && spin < 80) begin
                swd_ap_write(2'd1, 32'hE000_EDF0, ack);
                wait_for_dap_idle;
                swd_ap_read_poll(2'd3, value, ack);
                spin = spin + 1;
            end
            if (!value[17] || !core_halted) begin
                $display("FAIL: SoC DAP did not halt core DHCSR=%08h halted=%b",
                         value, core_halted);
                failures = failures + 1;
            end

            // Resume through the same path.
            swd_ap_write(2'd1, 32'hE000_EDF0, ack);
            wait_for_dap_idle;
            swd_ap_write(2'd3, 32'hA05F_0001, ack);
            wait_for_dap_idle;
            spin = 0;
            while (core_halted && spin < 40) begin
                swd_idle(4);
                spin = spin + 1;
            end
            if (core_halted) begin
                $display("FAIL: SoC DAP resume did not release core");
                failures = failures + 1;
            end

            // Physical DAP access to the FPB system-debug window.
            swd_ap_write(2'd1, 32'hE000_2000, ack);
            wait_for_dap_idle;
            swd_ap_read_poll(2'd3, value, ack);
            if (ack !== 3'b001 || value !== 32'h1000_0040) begin
                $display("FAIL: SoC DAP FPB_CTRL value=%08h ack=%b",
                         value, ack);
                failures = failures + 1;
            end
            swd_ap_write(2'd1, 32'hE000_2000, ack);
            wait_for_dap_idle;
            swd_ap_write(2'd3, 32'h0000_0003, ack);
            wait_for_dap_idle;
            swd_ap_write(2'd1, 32'hE000_2000, ack);
            wait_for_dap_idle;
            swd_ap_read_poll(2'd3, value, ack);
            if (ack !== 3'b001 || value[0] !== 1'b1) begin
                $display("FAIL: SoC DAP FPB enable value=%08h ack=%b",
                         value, ack);
                failures = failures + 1;
            end

            // Physical DAP access to SCS CPUID through the core PPB route.
            swd_ap_write(2'd1, 32'hE000_ED00, ack);
            wait_for_dap_idle;
            swd_ap_read_poll(2'd3, value, ack);
            if (ack !== 3'b001 || value !== 32'h410F_C231) begin
                $display("FAIL: SoC DAP SCS CPUID value=%08h ack=%b",
                         value, ack);
                failures = failures + 1;
            end
            // Drain the final posted AP read before switching transports.
            swd_dp_read(2'd3, value, ack);
        end
    endtask

    task wait_for_jtag_dap_idle;
        integer spin;
        reg sampled_tdo;
        begin
            spin = 0;
            while (dap_ap_busy && spin < 40) begin
                jtag_cycle(1'b0, 1'b0, sampled_tdo);
                spin = spin + 1;
            end
            if (dap_ap_busy) begin
                $display("FAIL: SoC JTAG DAP AP remained busy");
                failures = failures + 1;
            end
        end
    endtask

    task verify_jtag_dap;
        reg [31:0] value;
        reg [34:0] scan_input;
        reg [34:0] scan_output;
        reg [3:0] captured_ir;
        integer spin;
        begin
            jtag_reset;
            jtag_cycle(1'b0, 1'b0, scan_output[0]);
            scan_input = 35'b0;
            jtag_scan_dr(32, scan_input, scan_output);
            if (scan_output[31:0] !== 32'h4BA0_0477) begin
                $display("FAIL: SoC JTAG IDCODE=%08h",
                         scan_output[31:0]);
                failures = failures + 1;
            end

            jtag_scan_ir(4'hA, captured_ir);
            jtag_dp_write(2'd2, 32'h0000_0000);
            jtag_scan_ir(4'hB, captured_ir);
            jtag_ap_write(2'd1, 32'hE000_EDF0);
            wait_for_jtag_dap_idle;
            jtag_ap_write(2'd3, 32'hA05F_0003);
            wait_for_jtag_dap_idle;

            value = 32'b0;
            spin = 0;
            while (!value[17] && spin < 20) begin
                jtag_ap_write(2'd1, 32'hE000_EDF0);
                wait_for_jtag_dap_idle;
                jtag_ap_read(2'd3, value);
                spin = spin + 1;
            end
            if (!value[17] || !core_halted) begin
                $display(
                    "FAIL: SoC JTAG DAP did not halt core DHCSR=%08h exec_reset_n=%b sysreset=%b vectreset=%b",
                    value, dut.cpu.execution_reset_n,
                    dut.cpu.scs_sysresetreq, dut.cpu.scs_vectreset);
                failures = failures + 1;
            end

            jtag_ap_write(2'd1, 32'hE000_EDF0);
            wait_for_jtag_dap_idle;
            jtag_ap_write(2'd3, 32'hA05F_0001);
            wait_for_jtag_dap_idle;
            spin = 0;
            while (core_halted && spin < 40) begin
                jtag_cycle(1'b0, 1'b0, scan_output[0]);
                spin = spin + 1;
            end
            if (core_halted) begin
                $display("FAIL: SoC JTAG DAP resume did not release core");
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
        swclk = 1'b0;
        swdio_oe = 1'b0;
        swdio_drive = 1'b0;
        tck = 1'b0;
        tms = 1'b0;
        tdi = 1'b0;
        trace_ready = 1'b1;
        cfg_i_read_error = 1'b0;
        cfg_i_read_error_beat = 4'b0;
        cfg_d_write_error = 1'b0;
        cfg_d_read_error = 1'b0;
        cfg_d_read_error_beat = 4'b0;
        cycles = 0;
        trace_packet_count = 0;
        failures = 0;
        dap_test_done = 1'b0;
        repeat (5) @(posedge clk);
        reset_n = 1'b1;
        repeat (2) @(posedge clk);
        verify_debug_apb;
        verify_swd_dap;
        verify_jtag_dap;
        dap_test_done = 1'b1;
    end

    always @(negedge clk) begin
        if (reset_n) begin
            cycles = cycles + 1;
            if ($test$plusargs("TRACE"))
                $display("TRACE cyc=%0d pc=%08h state=%0d boot=%0d dreq=%b daddr=%08h dwe=%b dcache_state=%0d dbreq=%b dbaddr=%08h daxi_state=%0d dAW=%b/%b dW=%b/%b dB=%b/%b fstate=%0d freqaddr=%08h irc=%08h ir=%b/%b ibready=%b ifset=%0h iword=%0d iway=%0d istate=%0d iAR=%b/%b addr=%08h iR=%b data=%08h dAR=%b/%b daddr=%08h dR=%b data=%08h apb=%b/%b@%08h lock=%b fault=%b",
                         cycles, dut.cpu.instruction_pc, dut.cpu.core_state_q,
                         dut.cpu.boot_phase_q,
                         dut.core_data_req, dut.core_data_addr, dut.core_data_we,
                         dut.g_data_cache.data_cache.state_q, dut.data_burst_req,
                         dut.data_burst_addr,
                         dut.g_data_axi_master.data_axi.state_q,
                         d_awvalid, d_awready, d_wvalid, d_wready,
                         d_bvalid, d_bready,
                         dut.cpu.fetch_unit.state_q,
                         dut.cpu.fetch_unit.request_pc_q,
                         dut.core_instr_rdata, dut.core_instr_req,
                         dut.core_instr_ready, dut.instr_burst_ready,
                         dut.g_instruction_cache.instruction_cache.fill_set_q,
                         dut.g_instruction_cache.instruction_cache.request_word_q,
                         dut.g_instruction_cache.instruction_cache.fill_way_q,
                         dut.g_instruction_cache.instruction_cache.state_q,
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
                         dut.g_instruction_cache.instruction_cache.request_word_q,
                         dut.g_instruction_cache.instruction_cache.data_q[4],
                         dut.g_instruction_cache.instruction_cache.data_q[5],
                         dut.g_instruction_cache.instruction_cache.data_q[6],
                         dut.g_instruction_cache.instruction_cache.data_q[7],
                         dut.g_instruction_cache.instruction_cache.data_q[8],
                         dut.g_instruction_cache.instruction_cache.data_q[9],
                         dut.g_instruction_cache.instruction_cache.data_q[10],
                         dut.g_instruction_cache.instruction_cache.data_q[11]);
            if ((cycles >= 1200) && dap_test_done) begin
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
                if (dut.g_instruction_cache.instruction_cache.hit_count == 0 ||
                    dut.g_data_cache.data_cache.hit_count == 0) begin
                    $display("FAIL: expected cache hits I=%0d D=%0d",
                             dut.g_instruction_cache.instruction_cache.hit_count,
                             dut.g_data_cache.data_cache.hit_count);
                    failures = failures + 1;
                end
                if (!instr_cacheable || lockup || fault) begin
                    $display("FAIL: SoC status Icacheable=%b lockup=%b fault=%b",
                             instr_cacheable, lockup, fault);
                    failures = failures + 1;
                end
                if (trace_packet_count == 0) begin
                    $display("FAIL: SoC trace boundary emitted no packets");
                    failures = failures + 1;
                end
                if (failures == 0)
                    $display("PASS: cached AXI/APB SoC with debug APB, SWD/JTAG DAP, and trace");
                else
                    $display("FAIL: cached AXI/APB SoC (%0d failures)",
                             failures);
                $finish;
            end
        end
    end

    always @(posedge clk) begin
        if (reset_n && trace_valid && trace_ready)
            trace_packet_count <= trace_packet_count + 1;
    end

    always @(posedge clk) begin
        if ($test$plusargs("DAP_TRACE") &&
            (dut.dap_apb_psel || dut.dap_apb_penable ||
             dap_ap_busy)) begin
            $display("DAPTRACE t=%0t psel=%b pen=%b pwrite=%b paddr=%08h pready=%b busy=%b state=%0d dbgpsel=%b dbgpen=%b dbgpready=%b",
                     $time, dut.dap_apb_psel, dut.dap_apb_penable,
                     dut.dap_apb_pwrite, dut.dap_apb_paddr,
                     dut.dap_apb_pready, dap_ap_busy,
                     dut.g_debug.debug_transport.mem_ap.apb_state_q,
                     dut.debug_apb_psel, dut.debug_apb_penable,
                     dut.g_debug.debug_unit.pready);
        end
    end
endmodule

