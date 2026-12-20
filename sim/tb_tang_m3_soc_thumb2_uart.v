`timescale 1ns/1ps

// End-to-end Tang cacheless-SoC Thumb-2 fetch and UART test.
//
// The loaded program combines 32-bit MOVW, MOVT, and STR.W instructions with
// 16-bit instructions. The test reconstructs the serial UART stream and
// requires the exact "Hello world" payload.
module tb_tang_m3_soc_thumb2_uart #(
    parameter integer ENABLE_DEBUG = 1,
    parameter integer ENABLE_CACHES = 0,
    parameter integer ENABLE_DCACHE = ENABLE_CACHES,
    parameter integer CACHE_FLASH_ONLY = 0,
    parameter MEMFILE = "",
    parameter real CLOCK_HALF_NS = 5.0,
    parameter integer UART_BIT_NS = 1170
);
    reg clk = 1'b0;
    reg reset_n = 1'b0;
    reg [15:0] irq = 16'b0;
    reg event_in = 1'b0;

    wire [31:0] i_haddr;
    wire [2:0]  i_hburst;
    wire [2:0]  i_hsize;
    wire [1:0]  i_htrans;
    wire        i_hwrite;
    wire [3:0]  i_hprot;
    wire [31:0] i_hwdata;
    wire [3:0]  i_hstrb;
    wire        i_hready;
    wire        i_hreadyout;
    wire        i_hresp;
    wire [31:0] i_hrdata;

    wire [31:0] d_haddr;
    wire [2:0]  d_hburst;
    wire [2:0]  d_hsize;
    wire [1:0]  d_htrans;
    wire        d_hwrite;
    wire [3:0]  d_hprot;
    wire [31:0] d_hwdata;
    wire [3:0]  d_hstrb;
    wire        d_hready;
    wire        d_hreadyout;
    wire        d_hresp;
    wire [31:0] d_hrdata;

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
    reg external_uart_apb_seen = 1'b0;
    reg cacheable_instruction_seen = 1'b0;
    reg [7:0] uart_received [0:10];
    integer uart_char_index = 0;
    integer debug_cycle = 0;

    assign uart_rxd = 1'b1;
    assign qspi_io_in = qspi_io_oe ? qspi_io_out : 4'b0000;
    assign swdio = 1'bz;

    cortex_m3_soc_ahb #(
        .ENABLE_MPU(1'b0),
        .ENABLE_DEBUG(ENABLE_DEBUG),
        .ENABLE_CACHES(ENABLE_CACHES),
        .ENABLE_DCACHE(ENABLE_DCACHE),
        .CACHE_FLASH_ONLY(CACHE_FLASH_ONLY)
    ) dut (
        .clk(clk),
        .reset_n(reset_n),
        .irq(irq),
        .event_in(event_in),
        .m_ahb_i_haddr(i_haddr), .m_ahb_i_hburst(i_hburst),
        .m_ahb_i_hsize(i_hsize), .m_ahb_i_htrans(i_htrans),
        .m_ahb_i_hwrite(i_hwrite), .m_ahb_i_hprot(i_hprot),
        .m_ahb_i_hwdata(i_hwdata), .m_ahb_i_hstrb(i_hstrb),
        .m_ahb_i_hready(i_hready), .m_ahb_i_hresp(i_hresp),
        .m_ahb_i_hrdata(i_hrdata),
        .m_ahb_d_haddr(d_haddr), .m_ahb_d_hburst(d_hburst),
        .m_ahb_d_hsize(d_hsize), .m_ahb_d_htrans(d_htrans),
        .m_ahb_d_hwrite(d_hwrite), .m_ahb_d_hprot(d_hprot),
        .m_ahb_d_hwdata(d_hwdata), .m_ahb_d_hstrb(d_hstrb),
        .m_ahb_d_hready(d_hready), .m_ahb_d_hresp(d_hresp),
        .m_ahb_d_hrdata(d_hrdata),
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

    m3_ahb_lite_dual_port_ram #(
        .RAM_BYTES(32768),
        .LOAD_FIRMWARE(0)
    ) memory (
        .clk(clk),
        .reset_n(reset_n),
        .i_s_ahb_haddr(i_haddr),
        .i_s_ahb_hsize(i_hsize),
        .i_s_ahb_htrans(i_htrans),
        .i_s_ahb_hwrite(i_hwrite),
        .i_s_ahb_hprot(i_hprot),
        .i_s_ahb_hwdata(i_hwdata),
        .i_s_ahb_hstrb(i_hstrb),
        .i_s_ahb_hready(i_hready),
        .i_s_ahb_hreadyout(i_hreadyout),
        .i_s_ahb_hresp(i_hresp),
        .i_s_ahb_hrdata(i_hrdata),
        .d_s_ahb_haddr(d_haddr),
        .d_s_ahb_hsize(d_hsize),
        .d_s_ahb_htrans(d_htrans),
        .d_s_ahb_hwrite(d_hwrite),
        .d_s_ahb_hprot(d_hprot),
        .d_s_ahb_hwdata(d_hwdata),
        .d_s_ahb_hstrb(d_hstrb),
        .d_s_ahb_hready(d_hready),
        .d_s_ahb_hreadyout(d_hreadyout),
        .d_s_ahb_hresp(d_hresp),
        .d_s_ahb_hrdata(d_hrdata)
    );

    assign i_hready = i_hreadyout;
    assign d_hready = d_hreadyout;

    reg [1023:0] memory_image_path;
    initial begin
        if (!$value$plusargs("MEMFILE=%s", memory_image_path)) begin
            if (MEMFILE != "")
                memory_image_path = MEMFILE;
            else
                memory_image_path = "firmware.hex";
        end
        $readmemh(memory_image_path, memory.storage.mem_q);
    end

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
                if (CACHE_FLASH_ONLY && cacheable_instruction_seen) begin
                    $display(
                        "FAIL: RAM/ROM instruction fetch was cacheable"
                    );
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
        if (reset_n && instr_cacheable)
            cacheable_instruction_seen <= 1'b1;
    end

    always @(posedge clk) begin
        if (reset_n) begin
            debug_cycle <= debug_cycle + 1;
            if (($test$plusargs("TRACE") && debug_cycle < 300) ||
                $test$plusargs("TRACEALL"))
                $display("TRACE c=%0d state=%0d boot=%0d pc=%08h r0=%08h r1=%08h r2=%08h r3=%08h nzcv=%b%b%b%b ireq=%b irdy=%b ierr=%b iaddr=%08h iahb=%08h irdata=%08h iv=%b ipc=%08h op=%02h sub=%02h illegal=%b unsup=%b lockup=%b fault=%b uart_ctrl=%02h baud=%0d tx_count=%0d tx_state=%b txd=%b",
                         debug_cycle, dut.soc.cpu.core_state_q,
                         dut.soc.cpu.boot_phase_q,
                         dut.soc.cpu.architectural_pc_q,
                         dut.soc.cpu.regfile.r0_q,
                         dut.soc.cpu.regfile.r1_q, dut.soc.cpu.regfile.r2_q,
                         dut.soc.cpu.regfile.r3_q,
                         dut.soc.cpu.flag_n, dut.soc.cpu.flag_z,
                         dut.soc.cpu.flag_c, dut.soc.cpu.flag_v,
                         dut.soc.core_instr_req, dut.soc.core_instr_ready,
                         dut.soc.core_instr_error, dut.soc.core_instr_addr,
                         dut.soc.instruction_ahb_haddr,
                         dut.soc.core_instr_rdata, dut.soc.cpu.instruction_valid,
                         dut.soc.cpu.instruction_pc, dut.soc.cpu.dec_op_group,
                         dut.soc.cpu.dec_sub_op, dut.soc.cpu.dec_illegal,
                         dut.soc.cpu.dec_unsupported, lockup, fault,
                         dut.soc.uart.control_q, dut.soc.uart.bauddiv_q,
                         dut.soc.uart.tx_count_q, dut.soc.uart.tx_state_q,
                         uart_txd);
            if ($test$plusargs("DIVTRACE") &&
                ((dut.soc.cpu.core_state_q == 5'd6) || dut.soc.cpu.div_done))
                $display("DIVTRACE c=%0d state=%0d busy=%b done=%b numerator=%08h denominator=%08h quotient=%08h cycles=%0d",
                         debug_cycle, dut.soc.cpu.core_state_q,
                         dut.soc.cpu.div_busy, dut.soc.cpu.div_done,
                         dut.soc.cpu.divider.numerator,
                         dut.soc.cpu.divider.denominator,
                         dut.soc.cpu.div_quotient,
                         dut.soc.cpu.divider.cycles_remaining_q);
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
            if (dut.soc.uart.rx_push)
                uart_rx_frames <= uart_rx_frames + 1;
            if (dut.soc.uart.rx_push)
                uart_last_rx <= dut.soc.uart.rx_shift_q;
            if (dut.soc.uart.rx_apb_pop)
                uart_rx_pops <= uart_rx_pops + 1;
            if ($test$plusargs("PERIPHTRACE") &&
                dut.soc.core_data_req && dut.soc.core_data_ready) begin
                $display("PERIPHTRACE t=%0t we=%b addr=%08h wdata=%08h rdata=%08h",
                         $time, dut.soc.core_data_we, dut.soc.core_data_addr,
                         dut.soc.core_data_wdata, dut.soc.core_data_rdata);
                $display("PERIPHTRACE burst=%08h apb=%08h periph=%08h uart=%08h sel=%b pready=%b rx_empty=%b rx_count=%0d pop=%b pops=%0d",
                         dut.soc.data_burst_rdata[31:0],
                         dut.soc.data_apb_rdata[31:0],
                         dut.soc.peripheral_apb_prdata,
                         dut.soc.uart_apb_prdata,
                         dut.soc.uart_selected,
                         dut.soc.uart_apb_pready,
                         dut.soc.uart.rx_empty,
                         dut.soc.uart.rx_count_q,
                         dut.soc.uart.rx_apb_pop,
                         uart_rx_pops);
            end
            if ($test$plusargs("UARTTRACE") &&
                ((uart_txd !== uart_txd_previous) ||
                 (dut.soc.uart.rx_sync_q !== uart_rx_sync_previous) ||
                 (dut.soc.uart.rx_state_q != 2'd0))) begin
                $display("UARTTRACE t=%0t txd=%b rxd=%b sync=%b prev=%b state=%0d bit=%0d baud=%0d half=%0d",
                         $time, uart_txd, uart_rxd, dut.soc.uart.rx_sync_q,
                         dut.soc.uart.rx_sync_previous_q, dut.soc.uart.rx_state_q,
                         dut.soc.uart.rx_bit_index_q,
                         dut.soc.uart.rx_baud_count_q,
                         dut.soc.uart.rx_half_div);
            end
            uart_rx_sync_previous <= dut.soc.uart.rx_sync_q;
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
