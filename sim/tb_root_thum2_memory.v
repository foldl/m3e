`timescale 1ns/1ps

module tb_root_thum2_memory;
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
        .INIT_FILE("tests/thum2_memory.hex")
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
            if ($test$plusargs("TRACE") && dut.instruction_accept)
                $display("TRACE instr pc=%08h hw1=%04h hw2=%04h op=%0d rd=%0d rn=%0d imm=%08h pre=%b post=%b wb=%b add=%b",
                         dut.instruction_pc, dut.instruction_hw1,
                         dut.instruction_hw2, dut.dec_op_group,
                         dut.dec_rd, dut.dec_rn, dut.dec_imm32,
                         dut.dec_pre_index, dut.dec_post_index,
                         dut.dec_writeback, dut.dec_add_offset);
            if ($test$plusargs("TRACE") && dut.instruction_accept)
                $display("TRACE addr eff=%08h base=%08h off=%08h add=%b pre=%b wbval=%08h",
                         dut.memory_effective_address_comb,
                         dut.address_base_raw, dut.memory_offset,
                         dut.memory_add_offset, dut.dec_pre_index,
                         dut.memory_writeback_value_comb);
            if ($test$plusargs("TRACE") && dut.core_state_q == 4'd1 &&
                dut.bus_done)
                $display("TRACE mem done addr=%08h size=%0d load=%b wb=%b",
                         dut.mem_address_q, dut.ex_mem_size_q,
                         dut.mem_is_load_q, dut.ex_writeback_q);
            if (cycle == 800) begin
                expect_word(32'h0000_0055, dut.regfile.r3_q,
                            "LDR.W negative pre-index");
                expect_word(32'h0000_0044, dut.regfile.r0_q,
                            "writeback after negative index");
                expect_word(32'h0000_0055,
                            {memory.memory[71], memory.memory[70],
                             memory.memory[69], memory.memory[68]},
                            "STR.W immediate");
                expect_word(32'h0000_0000, lockup, "no lockup");
                expect_word(32'h0000_0000, fault, "no fault");
                if (failures == 0)
                    $display("PASS: Thumb-2 load/store and negative index");
                else
                    $display("FAIL: Thumb-2 load/store and negative index");
                $finish;
            end
        end
    end
endmodule
