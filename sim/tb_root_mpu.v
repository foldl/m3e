`timescale 1ns/1ps

module tb_root_mpu;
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
    integer unexpected_mpu_data_requests;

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
        .INIT_FILE("tests/mpu_fault.hex")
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
        unexpected_mpu_data_requests = 0;
        repeat (5) @(posedge clk);
        reset_n = 1'b1;
    end

    // A rejected data access must not reach the memory interface.
    always @(posedge clk) begin
        if (reset_n && data_req && (data_addr == 32'h0000_1000))
            unexpected_mpu_data_requests =
                unexpected_mpu_data_requests + 1;
    end

    always @(negedge clk) begin
        if (reset_n) begin
            cycle = cycle + 1;
            if ($test$plusargs("TRACE") && dut.instruction_accept)
                $display("TRACE pc=%08h hw=%04h dcheck=%b daddr=%08h dfault=%b allowed=%b cur=%0d",
                         dut.instruction_pc, dut.instruction_hw1,
                         dut.mpu_check_data,
                         dut.memory_effective_address_comb,
                         dut.mpu_data_fault,
                         dut.g_mpu.memory_protection_unit.data_allowed,
                         dut.current_exception);
            if ($test$plusargs("TRACE") &&
                (dut.mpu_data_fault || dut.scs_hardfault_set ||
                 dut.scs_hardfault_pending))
                $display("TRACE MPU pending dbg pc=%08h dcheck=%b daddr=%08h dfault=%b hfset=%b hfpend=%b sel=%b acc=%b state=%0d",
                         dut.instruction_pc, dut.mpu_check_data,
                         dut.memory_effective_address_comb, dut.mpu_data_fault,
                         dut.scs_hardfault_set, dut.scs_hardfault_pending,
                         dut.exception_select_valid, dut.instruction_accept,
                         dut.core_state_q);
            if (cycle == 900) begin
                $display("INFO: mpu_enable=%b base0=%08h attr0=%08h pc=%08h r1=%08h r7=%08h",
                         dut.g_mpu.memory_protection_unit.enable_q,
                         dut.g_mpu.memory_protection_unit.base_q[0],
                         dut.g_mpu.memory_protection_unit.attr_q[0],
                         dut.instruction_pc, dut.regfile.r1_q,
                         dut.regfile.r7_q);
                if (dut.regfile.r7_q !== 32'h0000_0055) begin
                    $display("FAIL: MPU HardFault handler marker=%08h",
                             dut.regfile.r7_q);
                    failures = failures + 1;
                end
                if (dut.regfile.r1_q[1] !== 1'b1) begin
                    $display("FAIL: CFSR DACCVIOL not set, CFSR=%08h",
                             dut.regfile.r1_q);
                    failures = failures + 1;
                end
                if (dut.current_exception !== 9'd3) begin
                    $display("FAIL: expected HardFault IPSR, actual=%0d",
                             dut.current_exception);
                    failures = failures + 1;
                end
                if (lockup) begin
                    $display("FAIL: MPU test entered lockup");
                    failures = failures + 1;
                end
                if (unexpected_mpu_data_requests != 0) begin
                    $display("FAIL: rejected MPU data access reached memory");
                    failures = failures + 1;
                end
                if (failures == 0)
                    $display("PASS: MPU data fault and HardFault entry");
                else
                    $display("FAIL: MPU integration (%0d failures)",
                             failures);
                $finish;
            end
        end
    end
endmodule

