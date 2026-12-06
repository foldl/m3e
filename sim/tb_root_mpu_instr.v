`timescale 1ns/1ps

module tb_root_mpu_instr;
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
    wire core_halted;
    wire core_retired;
    wire core_reg_ready;
    wire [31:0] core_reg_read_data;

    integer cycle;
    integer failures;
    integer forbidden_fetches;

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
        .fault(fault),
        .core_halted(core_halted),
        .core_retired(core_retired),
        .core_reg_ready(core_reg_ready),
        .core_reg_read_data(core_reg_read_data),
        .instr_cacheable(),
        .data_cacheable(),
        .data_bufferable(),
        .data_shareable(),
        .icache_enable(),
        .dcache_enable()
    );

    m3_memory_model #(
        .MEM_BYTES(32'd65536),
        .INSTR_WAIT_CYCLES(32'd1),
        .DATA_WAIT_CYCLES(32'd1),
        .INIT_FILE("tests/mpu_instr_fault.hex")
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
        forbidden_fetches = 0;
        repeat (5) @(posedge clk);
        reset_n = 1'b1;
    end

    // The forbidden fetch must be blocked before reaching the memory port.
    always @(posedge clk) begin
        if (reset_n && instr_req && (instr_addr == 32'h0000_0200))
            forbidden_fetches = forbidden_fetches + 1;
    end

    always @(negedge clk) begin
        if (reset_n) begin
            cycle = cycle + 1;
            if ($test$plusargs("TRACE") && dut.instruction_accept)
                $display("TRACE pc=%08h hw=%04h ifetch=%08h ifault=%b marks=%08h",
                         dut.instruction_pc, dut.instruction_hw1,
                         dut.fetch_instr_addr, dut.mpu_instruction_fault,
                         dut.regfile.r7_q);
            if (cycle == 900) begin
                $display("INFO: pc=%08h fetch=%08h ifault=%b enabled=%b base0=%08h attr0=%08h exception=%0d",
                         dut.instruction_pc, dut.fetch_instr_addr,
                         dut.mpu_instruction_fault,
                         dut.g_mpu.memory_protection_unit.enable_q,
                         dut.g_mpu.memory_protection_unit.base_q[0],
                         dut.g_mpu.memory_protection_unit.attr_q[0],
                         dut.current_exception);
                if (dut.regfile.r7_q !== 32'h0000_0055) begin
                    $display("FAIL: instruction-fault handler marker=%08h",
                             dut.regfile.r7_q);
                    failures = failures + 1;
                end
                if (dut.regfile.r1_q[0] !== 1'b1) begin
                    $display("FAIL: CFSR IACCVIOL not set, CFSR=%08h",
                             dut.regfile.r1_q);
                    failures = failures + 1;
                end
                if (dut.current_exception !== 9'd3) begin
                    $display("FAIL: expected HardFault IPSR, actual=%0d",
                             dut.current_exception);
                    failures = failures + 1;
                end
                if (forbidden_fetches != 0) begin
                    $display("FAIL: rejected instruction fetch reached memory");
                    failures = failures + 1;
                end
                if (lockup) begin
                    $display("FAIL: instruction MPU test entered lockup");
                    failures = failures + 1;
                end
                if (failures == 0)
                    $display("PASS: MPU instruction fault and HardFault entry");
                else
                    $display("FAIL: MPU instruction integration (%0d failures)",
                             failures);
                $finish;
            end
        end
    end
endmodule
