`timescale 1ns/1ps

module tb_root_exception_ldr;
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

    integer cycle;
    integer failures;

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
        .INIT_FILE("tests/exception_ldr_return.hex")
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
        repeat (5) @(posedge clk);
        reset_n = 1'b1;
    end

    always @(negedge clk) begin
        if (reset_n) begin
            cycle = cycle + 1;
            if ($test$plusargs("TRACE")) begin
                if (dut.instruction_accept)
                    $display("TRACE pc=%08h hw=%04h state=%0d exc=%0d loadret=%b",
                             dut.instruction_pc, dut.instruction_hw1,
                             dut.core_state_q, dut.current_exception,
                             dut.load_exception_return_candidate);
                if (data_req)
                    $display("TRACE data we=%b addr=%08h wdata=%08h rdata=%08h state=%0d",
                             data_we, data_addr, data_wdata,
                             data_rdata, dut.core_state_q);
                if (dut.psr_exception_entry)
                    $display("TRACE enter exc=%0d", dut.exception_number_q);
                if (dut.exception_unstack_complete)
                    $display("TRACE return pc=%08h xpsr=%08h",
                             dut.exception_restore_pc_q, data_rdata);
            end
            if (cycle == 1200) begin
                if (dut.regfile.r0_q !== 32'h0000_0033) begin
                    $display("FAIL: R0 restore expected=00000033 actual=%08h",
                             dut.regfile.r0_q);
                    failures = failures + 1;
                end
                if (dut.regfile.r7_q !== 32'h0000_0055) begin
                    $display("FAIL: post-return marker expected=00000055 actual=%08h",
                             dut.regfile.r7_q);
                    failures = failures + 1;
                end
                if (dut.current_exception !== 9'b0) begin
                    $display("FAIL: IPSR expected=0 actual=%0d",
                             dut.current_exception);
                    failures = failures + 1;
                end
                if (lockup !== 1'b0) begin
                    $display("FAIL: LDR return entered lockup");
                    failures = failures + 1;
                end
                if (failures == 0)
                    $display("PASS: exception return through LDR to PC");
                else
                    $display("FAIL: LDR exception return (%0d failures)",
                             failures);
                $finish;
            end
        end
    end
endmodule

