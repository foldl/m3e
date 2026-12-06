`timescale 1ns/1ps

module tb_root_irq;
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
        .INIT_FILE("tests/exception_irq.hex")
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

    task expect_word;
        input [31:0] expected;
        input [31:0] actual;
        input [255:0] label;
        begin
            if (expected !== actual) begin
                $display("FAIL: %0s expected=%08h actual=%08h",
                         label, expected, actual);
                failures = failures + 1;
            end
        end
    endtask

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
            if (cycle == 120)
                irq[0] = 1'b1;
            if (cycle == 125)
                irq[0] = 1'b0;

            if ($test$plusargs("TRACE") && dut.psr_exception_entry)
                $display("TRACE IRQ enter exc=%0d vector=%08h",
                         dut.exception_number_q, dut.bus_read_data);
            if ($test$plusargs("TRACE") && dut.instruction_accept)
                $display("TRACE instr pc=%08h hw=%04h op=%0d sys=%02h",
                         dut.instruction_pc, dut.instruction_hw1,
                         dut.dec_op_group, dut.dec_system_operation);
            if ($test$plusargs("TRACE") && dut.scs_hardfault_set)
                $display("TRACE hardfault set pc=%08h op=%0d sub=%02h",
                         dut.instruction_pc, dut.dec_op_group, dut.dec_sub_op);

            if (cycle == 1000) begin
                expect_word(32'h0000_0055,
                            {memory.memory[35], memory.memory[34],
                             memory.memory[33], memory.memory[32]},
                            "IRQ handler memory side effect");
                expect_word(32'h2000_0800, dut.regfile.sp_main_q,
                            "SP restored after IRQ");
                expect_word(9'b0, dut.current_exception,
                            "thread exception number");
                expect_word(32'h0000_0000, lockup, "no lockup");
                expect_word(32'h0000_0000, fault, "no fault");
                if (failures == 0)
                    $display("PASS: external IRQ entry/return");
                else
                    $display("FAIL: external IRQ entry/return");
                $finish;
            end
        end
    end
endmodule
