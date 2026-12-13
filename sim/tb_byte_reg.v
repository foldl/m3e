`timescale 1ns/1ps

module tb_byte_reg;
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
        .INIT_FILE("tests/byte_reg_bytes.hex")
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
        repeat (5) @(posedge clk);
        reset_n = 1'b1;
        repeat (200) @(posedge clk);
        $display("BYTES %02x %02x %02x %02x r7=%02x lockup=%b fault=%b",
                 memory.memory[64], memory.memory[65],
                 memory.memory[66], memory.memory[67],
                 dut.regfile.r7_q, lockup, fault);
        if ((memory.memory[64] == 8'h11) &&
            (memory.memory[65] == 8'h22) &&
            (memory.memory[66] == 8'h33) &&
            !lockup && !fault)
            $display("PASS: tb_byte_reg");
        else
            $display("FAIL: tb_byte_reg");
        $finish;
    end
endmodule
