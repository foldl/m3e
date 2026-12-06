`timescale 1ns/1ps

module tb_m3_irq;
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
    wire        sleep;
    wire        lockup;
    wire        fault;

    integer cycle;
    integer failures;
    reg     irq_pulse_done;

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
        .INSTR_WAIT_CYCLES(32'd1),
        .DATA_WAIT_CYCLES(32'd1),
        .INIT_FILE("tests/irq_external.hex")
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
        .inject_instr_error(1'b0),
        .inject_data_error(1'b0)
    );

    always #5 clk = ~clk;

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        irq = 16'b0;
        event_in = 1'b0;
        cycle = 0;
        failures = 0;
        irq_pulse_done = 1'b0;
        repeat (5) @(posedge clk);
        reset_n = 1'b1;
    end

    always @(negedge clk) begin
        if (reset_n) begin
            cycle = cycle + 1;

            // Assert after startup code has enabled IRQ0. The NVIC captures
            // the assertion and keeps it pending until the core accepts it.
            if ((cycle == 220) && !irq_pulse_done) begin
                irq[0] = 1'b1;
                irq_pulse_done = 1'b1;
            end
            if (cycle == 240)
                irq[0] = 1'b0;

            if ($test$plusargs("TRACE")) begin
                if (dut.instruction_accept)
                    $display("TRACE pc=%08h hw=%04h op=%0d sys=%02h sel=%b exc=%0d state=%0d",
                             dut.instruction_pc, dut.instruction_hw1,
                             dut.dec_op_group, dut.dec_system_operation,
                             dut.exception_select_valid,
                             dut.current_exception, dut.core_state_q);
                if (data_req)
                    $display("TRACE data we=%b addr=%08h wdata=%08h",
                             data_we, data_addr, data_wdata);
                if (dut.exception_select_valid)
                    $display("TRACE selected exception=%0d priority=%0d",
                             dut.exception_select_number,
                             dut.exception_select_priority);
                if ((cycle >= 210) && (cycle <= 245))
                    $display("TRACE nvic en=%04h pend=%04h active=%04h irq=%04h basepri=%02h primask=%b faultmask=%b",
                             dut.scs_enabled_irq, dut.scs_pending_irq,
                             dut.scs_active_irq, irq,
                             dut.basepri_q[7:0], dut.primask_q[0],
                             dut.faultmask_q[0]);
                if (dut.scs_write_enable)
                    $display("TRACE scs write off=%03h data=%08h strb=%b",
                             dut.scs_offset, dut.scs_write_data,
                             dut.scs_write_strobes);
            end

            if (cycle == 1400) begin
                if (dut.regfile.r6_q !== 32'h0000_0011) begin
                    $display("FAIL: main marker expected=00000011 actual=%08h",
                             dut.regfile.r6_q);
                    failures = failures + 1;
                end
                if (dut.regfile.r7_q !== 32'h0000_0055) begin
                    $display("FAIL: IRQ handler marker expected=00000055 actual=%08h",
                             dut.regfile.r7_q);
                    failures = failures + 1;
                end
                if (dut.regfile.sp_main_q !== 32'h0000_0800) begin
                    $display("FAIL: SP after IRQ return expected=00000800 actual=%08h",
                             dut.regfile.sp_main_q);
                    failures = failures + 1;
                end
                if (lockup !== 1'b0 || fault !== 1'b0) begin
                    $display("FAIL: IRQ run lockup=%b fault=%b",
                             lockup, fault);
                    failures = failures + 1;
                end
                if (failures == 0)
                    $display("PASS: NVIC external interrupt entry/return");
                else
                    $display("FAIL: external interrupt test (%0d failures)",
                             failures);
                $finish;
            end
        end
    end
endmodule

