`timescale 1ns / 1ps

module tb_cortex_m3_core #(
    parameter [31:0] INSTR_WAIT_CYCLES = 32'd0,
    parameter [31:0] DATA_WAIT_CYCLES  = 32'd0
);

    reg clk;
    reg reset_n;
    reg [15:0] irq;
    reg event_in;

    wire        instr_req;
    wire [31:0] instr_addr;
    wire [31:0] instr_rdata;
    wire        instr_ready;
    wire        instr_error;

    wire        data_req;
    wire        data_we;
    wire [31:0] data_addr;
    wire [31:0] data_wdata;
    wire [3:0]  data_wstrb;
    wire [31:0] data_rdata;
    wire        data_ready;
    wire        data_error;

    wire sleep;
    wire lockup;
    wire fault;

    reg inject_instr_error;
    reg inject_data_error;

    integer m3_failure_count;
    integer cycle_count;
    integer max_cycles;
    integer reset_cycles;
    integer instr_request_count;
    integer data_request_count;
    integer request_errors;
    integer expect_fetch_addr_arg;
    integer fail_on_lockup_arg;
    integer lockup_plusarg_value;
    reg [31:0] expected_fetch_addr;
    reg [31:0] first_instr_addr;
    reg first_instr_seen;
    reg lockup_seen;

    // A 100 MHz simulation clock is only a testbench time base. No RTL timing
    // depends on this value.
    always #5 clk = ~clk;

    cortex_m3_core dut (
        .clk(clk),
        .reset_n(reset_n),
        .instr_req(instr_req),
        .instr_addr(instr_addr),
        .instr_rdata(instr_rdata),
        .instr_ready(instr_ready),
        .instr_error(instr_error),
        .data_req(data_req),
        .data_we(data_we),
        .data_addr(data_addr),
        .data_wdata(data_wdata),
        .data_wstrb(data_wstrb),
        .data_rdata(data_rdata),
        .data_ready(data_ready),
        .data_error(data_error),
        .irq(irq),
        .event_in(event_in),
        .debug_halt_request(1'b0),
        .debug_resume_request(1'b0),
        .debug_step_request(1'b0),
        .debug_reg_access_valid(1'b0),
        .debug_reg_access_write(1'b0),
        .debug_reg_selector(7'b0),
        .debug_reg_write_data(32'b0),
        .debug_enable(1'b0),
        .debug_trace_enable(1'b0),
        .debug_vector_catch(11'b0),
        .debug_ppb_psel(1'b0),
        .debug_ppb_penable(1'b0),
        .debug_ppb_pwrite(1'b0),
        .debug_ppb_paddr(32'b0),
        .debug_ppb_pwdata(32'b0),
        .debug_ppb_pstrb(4'b0),
        .debug_ppb_pready(),
        .debug_ppb_prdata(),
        .debug_ppb_pslverr(),
        .trace_ready(1'b0),
        .sleep(sleep),
        .lockup(lockup),
        .fault(fault)
    );

    m3_memory_model #(
        .MEM_BYTES(32'd65536),
        .INSTR_WAIT_CYCLES(INSTR_WAIT_CYCLES),
        .DATA_WAIT_CYCLES(DATA_WAIT_CYCLES)
    ) memory (
        .clk(clk),
        .reset_n(reset_n),
        .instr_req(instr_req),
        .instr_addr(instr_addr),
        .instr_rdata(instr_rdata),
        .instr_ready(instr_ready),
        .instr_error(instr_error),
        .data_req(data_req),
        .data_we(data_we),
        .data_addr(data_addr),
        .data_wdata(data_wdata),
        .data_wstrb(data_wstrb),
        .data_rdata(data_rdata),
        .data_ready(data_ready),
        .data_error(data_error),
        .inject_instr_error(inject_instr_error),
        .inject_data_error(inject_data_error)
    );

    `include "m3_smoke_test.vh"

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        irq = 16'h0000;
        event_in = 1'b0;
        inject_instr_error = 1'b0;
        inject_data_error = 1'b0;
        m3_failure_count = 0;
        cycle_count = 0;
        instr_request_count = 0;
        data_request_count = 0;
        request_errors = 0;
        first_instr_seen = 1'b0;
        first_instr_addr = 32'h0000_0000;
        lockup_seen = 1'b0;

        if (!$value$plusargs("MAX_CYCLES=%d", max_cycles)) begin
            max_cycles = 2000;
        end
        if (!$value$plusargs("RESET_CYCLES=%d", reset_cycles)) begin
            reset_cycles = 8;
        end
        expect_fetch_addr_arg =
            $value$plusargs("EXPECT_FETCH_ADDR=%h", expected_fetch_addr);
        fail_on_lockup_arg =
            $value$plusargs("FAIL_ON_LOCKUP=%d", lockup_plusarg_value);
        if (fail_on_lockup_arg != 0) begin
            fail_on_lockup_arg = lockup_plusarg_value;
        end else begin
            // Zero is indistinguishable from an absent plusarg. The smoke
            // script explicitly sets 1, while standalone users may set 0.
            fail_on_lockup_arg = 1;
        end

        repeat (reset_cycles) @(posedge clk);
        reset_n = 1'b1;
    end

    // Observe at the falling edge, after all nonblocking state updates from the
    // preceding rising edge are complete.
    always @(negedge clk) begin
        if (reset_n) begin
            cycle_count = cycle_count + 1;

            m3_check_known1(instr_req, "instr_req is known");
            m3_check_known32(instr_addr, "instr_addr is known");
            m3_check_known1(data_req, "data_req is known");
            m3_check_known1(data_we, "data_we is known");
            m3_check_known32(data_addr, "data_addr is known");
            m3_check_known32(data_wdata, "data_wdata is known");
            m3_check_known1(lockup, "lockup is known");
            m3_check_known1(fault, "fault is known");

            if (instr_req) begin
                instr_request_count = instr_request_count + 1;
                if (!first_instr_seen) begin
                    first_instr_seen = 1'b1;
                    first_instr_addr = instr_addr;
                    m3_check_equal32(instr_addr[0], 1'b0,
                                     "first fetch is halfword aligned");
                    if (expect_fetch_addr_arg != 0) begin
                        m3_check_equal32(instr_addr, expected_fetch_addr,
                                         "first fetch address");
                    end
                end
            end

            if (data_req) begin
                data_request_count = data_request_count + 1;
            end

            if (instr_error || data_error) begin
                request_errors = request_errors + 1;
                m3_failure_count = m3_failure_count + 1;
                $display("FAIL: unexpected memory error instr=%0b data=%0b time=%0t",
                         instr_error, data_error, $time);
            end

            if (lockup) begin
                lockup_seen = 1'b1;
            end

            if (cycle_count >= max_cycles) begin
                m3_check_true(first_instr_seen,
                              "core issued at least one instruction fetch");
                if (fail_on_lockup_arg != 0) begin
                    m3_check_true(!lockup_seen,
                                  "core did not enter lockup");
                end

                $display("SUMMARY: cycles=%0d instr_requests=%0d data_requests=%0d lockup=%0b fault=%0b",
                         cycle_count, instr_request_count,
                         data_request_count, lockup_seen, fault);
                if (m3_failure_count == 0) begin
                    $display("PASS: Cortex-M3 smoke test");
                    $finish;
                end else begin
                    $display("FAIL: Cortex-M3 smoke test had %0d failure(s)",
                             m3_failure_count);
                    $fatal(1, "Smoke test failed.");
                end
                $finish;
            end
        end
    end

endmodule

