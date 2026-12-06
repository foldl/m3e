`timescale 1ns/1ps

// End-to-end Tang cacheless-SoC Thumb-2 fetch and UART test.
//
// The loaded program combines 32-bit MOVW, MOVT, and STR.W instructions with
// 16-bit instructions. The test reconstructs the serial UART stream and
// requires the exact "Hello world" payload.
module tb_tang_m3_soc_thumb2_uart #(
    parameter integer ENABLE_DEBUG = 0,
    parameter integer ENABLE_CACHES = 0,
    parameter MEMFILE = "",
    parameter real CLOCK_HALF_NS = 5.0,
    parameter integer UART_BIT_NS = 2340
);
    reg clk = 1'b0;
    reg reset_n = 1'b0;
    reg [15:0] irq = 16'b0;
    reg event_in = 1'b0;

    wire [0:0] i_awid;
    wire [31:0] i_awaddr;
    wire [3:0] i_awlen;
    wire [2:0] i_awsize;
    wire [1:0] i_awburst;
    wire [2:0] i_awprot;
    wire i_awvalid;
    wire i_awready;
    wire [31:0] i_wdata;
    wire [3:0] i_wstrb;
    wire i_wlast;
    wire i_wvalid;
    wire i_wready;
    wire [0:0] i_bid;
    wire [1:0] i_bresp;
    wire i_bvalid;
    wire i_bready;
    wire [0:0] i_arid;
    wire [31:0] i_araddr;
    wire [3:0] i_arlen;
    wire [2:0] i_arsize;
    wire [1:0] i_arburst;
    wire [2:0] i_arprot;
    wire i_arvalid;
    wire i_arready;
    wire [0:0] i_rid;
    wire [31:0] i_rdata;
    wire [1:0] i_rresp;
    wire i_rlast;
    wire i_rvalid;
    wire i_rready;

    wire [0:0] d_awid;
    wire [31:0] d_awaddr;
    wire [3:0] d_awlen;
    wire [2:0] d_awsize;
    wire [1:0] d_awburst;
    wire [2:0] d_awprot;
    wire d_awvalid;
    wire d_awready;
    wire [31:0] d_wdata;
    wire [3:0] d_wstrb;
    wire d_wlast;
    wire d_wvalid;
    wire d_wready;
    wire [0:0] d_bid;
    wire [1:0] d_bresp;
    wire d_bvalid;
    wire d_bready;
    wire [0:0] d_arid;
    wire [31:0] d_araddr;
    wire [3:0] d_arlen;
    wire [2:0] d_arsize;
    wire [1:0] d_arburst;
    wire [2:0] d_arprot;
    wire d_arvalid;
    wire d_arready;
    wire [0:0] d_rid;
    wire [31:0] d_rdata;
    wire [1:0] d_rresp;
    wire d_rlast;
    wire d_rvalid;
    wire d_rready;

    wire apb_psel;
    wire apb_penable;
    wire apb_pwrite;
    wire [31:0] apb_paddr;
    wire [31:0] apb_pwdata;
    wire [3:0] apb_pstrb;
    wire apb_pready;
    wire [31:0] apb_prdata;
    wire apb_pslverr;

    wire uart_txd;
    wire uart_rxd;
    wire uart_irq;
    wire qspi_sclk;
    wire qspi_cs_n;
    wire [3:0] qspi_io_out;
    wire [3:0] qspi_io_oe;
    wire [3:0] qspi_io_in;
    wire qspi_irq;
    wire [31:0] gpio_pad;
    wire gpio_irq;

    reg dbg_psel = 1'b0;
    reg dbg_penable = 1'b0;
    reg dbg_pwrite = 1'b0;
    reg [31:0] dbg_paddr = 32'b0;
    reg [31:0] dbg_pwdata = 32'b0;
    reg [3:0] dbg_pstrb = 4'b0;
    wire dbg_pready;
    wire [31:0] dbg_prdata;
    wire dbg_pslverr;

    reg swclk = 1'b0;
    wire swdio;
    reg tck = 1'b0;
    reg tms = 1'b0;
    reg tdi = 1'b0;
    wire tdo;
    wire dap_ap_busy;
    wire trace_valid;
    wire [2:0] trace_kind;
    wire [31:0] trace_pc;
    wire [31:0] trace_address;
    wire [31:0] trace_data;
    wire [8:0] trace_exception;
    wire sleep;
    wire lockup;
    wire fault;
    wire core_halted;
    wire instr_cacheable;
    wire data_cacheable;
    wire data_bufferable;
    wire data_shareable;

    integer failures = 0;
    integer cycles = 0;
    integer uart_txd_fall_edges = 0;
    integer uart_rx_frames = 0;
    integer uart_rx_pops = 0;
    reg checked = 1'b0;
    reg uart_txd_previous = 1'b1;
    reg uart_rx_sync_previous = 1'b1;
    reg [7:0] uart_last_rx = 8'b0;
    reg external_internal_axi_seen = 1'b0;
    reg external_uart_apb_seen = 1'b0;
    reg [7:0] uart_received [0:10];
    integer uart_char_index = 0;
    integer debug_cycle = 0;

    assign uart_rxd = 1'b1;
    assign qspi_io_in = qspi_io_oe ? qspi_io_out : 4'b0000;
    assign swdio = 1'bz;

    cortex_m3_soc #(
        .ENABLE_MPU(1'b0),
        .ENABLE_DEBUG(ENABLE_DEBUG),
        .ENABLE_CACHES(ENABLE_CACHES)
    ) dut (
        .clk(clk),
        .reset_n(reset_n),
        .irq(irq),
        .event_in(event_in),
        .m_axi_i_awid(i_awid), .m_axi_i_awaddr(i_awaddr),
        .m_axi_i_awlen(i_awlen), .m_axi_i_awsize(i_awsize),
        .m_axi_i_awburst(i_awburst), .m_axi_i_awprot(i_awprot),
        .m_axi_i_awvalid(i_awvalid), .m_axi_i_awready(i_awready),
        .m_axi_i_wdata(i_wdata), .m_axi_i_wstrb(i_wstrb),
        .m_axi_i_wlast(i_wlast), .m_axi_i_wvalid(i_wvalid),
        .m_axi_i_wready(i_wready), .m_axi_i_bid(i_bid),
        .m_axi_i_bresp(i_bresp), .m_axi_i_bvalid(i_bvalid),
        .m_axi_i_bready(i_bready),
        .m_axi_i_arid(i_arid), .m_axi_i_araddr(i_araddr),
        .m_axi_i_arlen(i_arlen), .m_axi_i_arsize(i_arsize),
        .m_axi_i_arburst(i_arburst), .m_axi_i_arprot(i_arprot),
        .m_axi_i_arvalid(i_arvalid), .m_axi_i_arready(i_arready),
        .m_axi_i_rid(i_rid), .m_axi_i_rdata(i_rdata),
        .m_axi_i_rresp(i_rresp), .m_axi_i_rlast(i_rlast),
        .m_axi_i_rvalid(i_rvalid), .m_axi_i_rready(i_rready),
        .m_axi_d_awid(d_awid), .m_axi_d_awaddr(d_awaddr),
        .m_axi_d_awlen(d_awlen), .m_axi_d_awsize(d_awsize),
        .m_axi_d_awburst(d_awburst), .m_axi_d_awprot(d_awprot),
        .m_axi_d_awvalid(d_awvalid), .m_axi_d_awready(d_awready),
        .m_axi_d_wdata(d_wdata), .m_axi_d_wstrb(d_wstrb),
        .m_axi_d_wlast(d_wlast), .m_axi_d_wvalid(d_wvalid),
        .m_axi_d_wready(d_wready), .m_axi_d_bid(d_bid),
        .m_axi_d_bresp(d_bresp), .m_axi_d_bvalid(d_bvalid),
        .m_axi_d_bready(d_bready),
        .m_axi_d_arid(d_arid), .m_axi_d_araddr(d_araddr),
        .m_axi_d_arlen(d_arlen), .m_axi_d_arsize(d_arsize),
        .m_axi_d_arburst(d_arburst), .m_axi_d_arprot(d_arprot),
        .m_axi_d_arvalid(d_arvalid), .m_axi_d_arready(d_arready),
        .m_axi_d_rid(d_rid), .m_axi_d_rdata(d_rdata),
        .m_axi_d_rresp(d_rresp), .m_axi_d_rlast(d_rlast),
        .m_axi_d_rvalid(d_rvalid), .m_axi_d_rready(d_rready),
        .m_apb_psel(apb_psel), .m_apb_penable(apb_penable),
        .m_apb_pwrite(apb_pwrite), .m_apb_paddr(apb_paddr),
        .m_apb_pwdata(apb_pwdata), .m_apb_pstrb(apb_pstrb),
        .m_apb_pready(apb_pready), .m_apb_prdata(apb_prdata),
        .m_apb_pslverr(apb_pslverr),
        .uart_txd(uart_txd), .uart_rxd(uart_rxd),
        .uart_irq(uart_irq),
        .qspi_sclk(qspi_sclk), .qspi_cs_n(qspi_cs_n),
        .qspi_io_out(qspi_io_out), .qspi_io_oe(qspi_io_oe),
        .qspi_io_in(qspi_io_in), .qspi_irq(qspi_irq),
        .gpio_pad(gpio_pad), .gpio_irq(gpio_irq),
        .dbg_psel(dbg_psel), .dbg_penable(dbg_penable),
        .dbg_pwrite(dbg_pwrite), .dbg_paddr(dbg_paddr),
        .dbg_pwdata(dbg_pwdata), .dbg_pstrb(dbg_pstrb),
        .dbg_pready(dbg_pready), .dbg_prdata(dbg_prdata),
        .dbg_pslverr(dbg_pslverr),
        .swclk(swclk), .swdio(swdio), .tck(tck), .tms(tms),
        .tdi(tdi), .tdo(tdo), .dap_ap_busy(dap_ap_busy),
        .trace_ready(1'b1), .trace_valid(trace_valid),
        .trace_kind(trace_kind), .trace_pc(trace_pc),
        .trace_address(trace_address), .trace_data(trace_data),
        .trace_exception(trace_exception),
        .sleep(sleep), .lockup(lockup), .fault(fault),
        .core_halted(core_halted),
        .instr_cacheable(instr_cacheable),
        .data_cacheable(data_cacheable),
        .data_bufferable(data_bufferable),
        .data_shareable(data_shareable)
    );

    m3_axi_shared_memory_model #(
        .WAIT_CYCLES(1),
        .MEMFILE(MEMFILE)
    ) memory (
        .clk(clk),
        .reset_n(reset_n),
        .cfg_i_read_error(1'b0),
        .cfg_i_read_error_beat(4'b0),
        .cfg_d_write_error(1'b0),
        .cfg_d_read_error(1'b0),
        .cfg_d_read_error_beat(4'b0),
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

    m3_apb_test_reg external_apb (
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

    always #(CLOCK_HALF_NS) clk = ~clk;

    task receive_uart_frame;
        reg [7:0] value;
        integer bit_index;
        begin
            #(UART_BIT_NS + (UART_BIT_NS / 2));
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                value[bit_index] = uart_txd;
                #UART_BIT_NS;
            end
            if (!uart_txd) begin
                $display("FAIL: UART stop bit was low");
                failures = failures + 1;
                $finish;
            end
            uart_received[uart_char_index] = value;
            uart_char_index = uart_char_index + 1;

            if (uart_char_index == 11) begin
                checked = 1'b1;
                if (uart_received[0]  !== 8'h48 ||
                    uart_received[1]  !== 8'h65 ||
                    uart_received[2]  !== 8'h6C ||
                    uart_received[3]  !== 8'h6C ||
                    uart_received[4]  !== 8'h6F ||
                    uart_received[5]  !== 8'h20 ||
                    uart_received[6]  !== 8'h77 ||
                    uart_received[7]  !== 8'h6F ||
                    uart_received[8]  !== 8'h72 ||
                    uart_received[9]  !== 8'h6C ||
                    uart_received[10] !== 8'h64)
                    failures = failures + 1;
                if (lockup || fault) begin
                    $display("FAIL: core status lockup=%b fault=%b",
                             lockup, fault);
                    failures = failures + 1;
                end
                if (failures == 0) begin
                    if (ENABLE_CACHES)
                        $display("PASS: cache-enabled SoC Thumb-2 UART Hello world");
                    else
                        $display("PASS: cacheless SoC Thumb-2 UART Hello world");
                end else begin
                    if (ENABLE_CACHES)
                        $display("FAIL: cache-enabled SoC Thumb-2 UART");
                    else
                        $display("FAIL: cacheless SoC Thumb-2 UART");
                end
                $finish;
            end
        end
    endtask

    always @(negedge uart_txd)
        if (reset_n && !checked)
            receive_uart_frame();

    always @(posedge clk) begin
        if (reset_n) begin
            debug_cycle <= debug_cycle + 1;
            if (($test$plusargs("TRACE") && debug_cycle < 300) ||
                $test$plusargs("TRACEALL"))
                $display("TRACE c=%0d state=%0d boot=%0d pc=%08h r0=%08h r1=%08h r2=%08h r3=%08h nzcv=%b%b%b%b ireq=%b irdy=%b ierr=%b iaddr=%08h irdata=%08h iv=%b ipc=%08h op=%02h sub=%02h illegal=%b unsup=%b lockup=%b fault=%b uart_ctrl=%02h baud=%0d tx_count=%0d tx_state=%b txd=%b",
                         debug_cycle, dut.cpu.core_state_q,
                         dut.cpu.boot_phase_q, dut.cpu.architectural_pc_q,
                         dut.cpu.regfile.r0_q,
                         dut.cpu.regfile.r1_q, dut.cpu.regfile.r2_q,
                         dut.cpu.regfile.r3_q,
                         dut.cpu.flag_n, dut.cpu.flag_z,
                         dut.cpu.flag_c, dut.cpu.flag_v,
                         dut.core_instr_req, dut.core_instr_ready,
                         dut.core_instr_error, dut.core_instr_addr,
                         dut.core_instr_rdata, dut.cpu.instruction_valid,
                         dut.cpu.instruction_pc, dut.cpu.dec_op_group,
                         dut.cpu.dec_sub_op, dut.cpu.dec_illegal,
                         dut.cpu.dec_unsupported, lockup, fault,
                         dut.uart.control_q, dut.uart.bauddiv_q,
                         dut.uart.tx_count_q, dut.uart.tx_state_q,
                         uart_txd);
            if ($test$plusargs("DIVTRACE") &&
                ((dut.cpu.core_state_q == 5'd6) || dut.cpu.div_done))
                $display("DIVTRACE c=%0d state=%0d busy=%b done=%b numerator=%08h denominator=%08h quotient=%08h cycles=%0d",
                         debug_cycle, dut.cpu.core_state_q,
                         dut.cpu.div_busy, dut.cpu.div_done,
                         dut.cpu.divider.numerator,
                         dut.cpu.divider.denominator,
                         dut.cpu.div_quotient,
                         dut.cpu.divider.cycles_remaining_q);
        end
    end

    initial begin
        repeat (5) @(posedge clk);
        reset_n = 1'b1;
    end

    always @(posedge clk) begin
        if (reset_n) begin
            uart_txd_previous <= uart_txd;
            if (uart_txd_previous && !uart_txd)
                uart_txd_fall_edges <= uart_txd_fall_edges + 1;
            if (dut.uart.rx_push)
                uart_rx_frames <= uart_rx_frames + 1;
            if (dut.uart.rx_push)
                uart_last_rx <= dut.uart.rx_shift_q;
            if (dut.uart.rx_apb_pop)
                uart_rx_pops <= uart_rx_pops + 1;
            if ($test$plusargs("PERIPHTRACE") &&
                dut.core_data_req && dut.core_data_ready) begin
                $display("PERIPHTRACE t=%0t we=%b addr=%08h wdata=%08h rdata=%08h",
                         $time, dut.core_data_we, dut.core_data_addr,
                         dut.core_data_wdata, dut.core_data_rdata);
                $display("PERIPHTRACE burst=%08h apb=%08h periph=%08h uart=%08h sel=%b pready=%b rx_empty=%b rx_count=%0d pop=%b pops=%0d",
                         dut.data_burst_rdata[31:0],
                         dut.data_apb_rdata[31:0],
                         dut.peripheral_apb_prdata,
                         dut.uart_apb_prdata,
                         dut.uart_selected,
                         dut.uart_apb_pready,
                         dut.uart.rx_empty,
                         dut.uart.rx_count_q,
                         dut.uart.rx_apb_pop,
                         uart_rx_pops);
            end
            if ($test$plusargs("UARTTRACE") &&
                ((uart_txd !== uart_txd_previous) ||
                 (dut.uart.rx_sync_q !== uart_rx_sync_previous) ||
                 (dut.uart.rx_state_q != 2'd0))) begin
                $display("UARTTRACE t=%0t txd=%b rxd=%b sync=%b prev=%b state=%0d bit=%0d baud=%0d half=%0d",
                         $time, uart_txd, uart_rxd, dut.uart.rx_sync_q,
                         dut.uart.rx_sync_previous_q, dut.uart.rx_state_q,
                         dut.uart.rx_bit_index_q, dut.uart.rx_baud_count_q,
                         dut.uart.rx_half_div);
            end
            uart_rx_sync_previous <= dut.uart.rx_sync_q;
        end
    end

    initial begin
        repeat (60000) @(posedge clk);
        if (!checked) begin
            $display("FAIL: CPU peripheral integration timeout");
            $finish;
        end
    end
endmodule
