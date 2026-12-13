`timescale 1ns/1ps

module tb_subword_audit;
    reg clk;
    reg reset_n;
    wire instr_req;
    wire [31:0] instr_addr;
    wire [31:0] instr_rdata;
    wire instr_ready;
    wire instr_error;
    wire data_req;
    wire data_we;
    wire [31:0] data_addr;
    wire [31:0] data_wdata;
    wire [3:0] data_wstrb;
    wire [31:0] data_rdata;
    wire data_ready;
    wire data_error;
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
        .irq(16'b0),
        .event_in(1'b0),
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
        .INIT_FILE("tests/subword_audit.hex")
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

    function [31:0] memory_word;
        input integer address;
        begin
            memory_word = {memory.memory[address + 3],
                           memory.memory[address + 2],
                           memory.memory[address + 1],
                           memory.memory[address]};
        end
    endfunction

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        cycle = 0;
        failures = 0;
        repeat (5) @(posedge clk);
        reset_n = 1'b1;
    end

    always @(negedge clk) begin
        if (reset_n) begin
            cycle = cycle + 1;
            if (cycle == 1200) begin
                expect_word(32'h1122_3344, memory_word('h300),
                            "F8 word register load");
                expect_word(32'h0000_005A, memory_word('h304),
                            "F8 byte register load");
                expect_word(32'h0000_7788, memory_word('h308),
                            "F8 halfword register load");
                expect_word(32'h5566_7788, memory_word('h30C),
                            "F8 shifted word register load");
                expect_word(32'hFFFF_FF80, memory_word('h310),
                            "LDRSB immediate sign extension");
                expect_word(32'hFFFF_8000, memory_word('h314),
                            "LDRSH immediate sign extension");
                expect_word(32'hFFFF_FF81, memory_word('h318),
                            "LDRSB register sign extension");
                expect_word(32'hFFFF_8000, memory_word('h31C),
                            "LDRSH register sign extension");

                expect_word(32'h13BE_EF10, memory_word('h240),
                            "halfword offset-one neighbors");
                expect_word(32'h0000_BEEF, memory_word('h320),
                            "halfword offset-one load");
                expect_word(32'hCD22_2120, memory_word('h248),
                            "halfword offset-three low word");
                expect_word(32'h2726_25AB, memory_word('h24C),
                            "halfword offset-three high word");
                expect_word(32'h0000_ABCD, memory_word('h324),
                            "halfword offset-three load");

                expect_word(32'h2233_4430, memory_word('h250),
                            "word offset-one low word");
                expect_word(32'h3736_3511, memory_word('h254),
                            "word offset-one high word");
                expect_word(32'h1122_3344, memory_word('h328),
                            "word offset-one load");
                expect_word(32'h7788_4140, memory_word('h258),
                            "word offset-two low word");
                expect_word(32'h4746_5566, memory_word('h25C),
                            "word offset-two high word");
                expect_word(32'h5566_7788, memory_word('h32C),
                            "word offset-two load");
                expect_word(32'hD452_5150, memory_word('h260),
                            "word offset-three low word");
                expect_word(32'h57A1_B2C3, memory_word('h264),
                            "word offset-three high word");
                expect_word(32'hA1B2_C3D4, memory_word('h330),
                            "word offset-three load");

                expect_word(32'hA55A_5A00, dut.system_control.actlr_q,
                            "scalar PPB subword lanes");
                expect_word(32'h0000_0055, dut.regfile.r7_q,
                            "program completion marker");
                expect_word(32'h0000_0000, lockup, "no lockup");
                expect_word(32'h0000_0000, fault, "no fault");
                if (failures == 0)
                    $display("PASS: signed and unaligned subword accesses");
                else
                    $display("FAIL: signed and unaligned subword accesses");
                $finish;
            end
        end
    end
endmodule
