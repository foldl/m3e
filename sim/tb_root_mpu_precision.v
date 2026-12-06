`timescale 1ns/1ps

module mpu_precision_fixture #(
    parameter NAME = "",
    parameter INIT_FILE = "",
    parameter [31:0] FORBIDDEN_LO = 32'hFFFF_FFFF,
    parameter [31:0] FORBIDDEN_HI = 32'h0000_0000
) (
    input  wire        clk,
    input  wire        reset_n,
    output wire [31:0] forbidden_requests,
    output wire [31:0] r2,
    output wire [31:0] r3,
    output wire [31:0] r6,
    output wire [31:0] r7,
    output wire [31:0] r8,
    output wire [31:0] r9,
    output wire [31:0] r10,
    output wire [31:0] memory_1018,
    output wire [31:0] memory_101c,
    output wire [31:0] memory_1020,
    output wire [8:0]  current_exception,
    output wire [31:0] mpu_ctrl,
    output wire        faultmask,
    output wire        faultmask_seen,
    output wire        invalid_faultmask_priority,
    output wire        lockup,
    output wire        fault
);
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
    wire        core_halted;
    wire        core_retired;
    wire        core_reg_ready;
    wire [31:0] core_reg_read_data;

    reg [31:0] forbidden_requests_q;
    reg        faultmask_seen_q;
    reg        invalid_faultmask_priority_q;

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
        .INIT_FILE(INIT_FILE)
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

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            forbidden_requests_q <= 32'b0;
            faultmask_seen_q <= 1'b0;
            invalid_faultmask_priority_q <= 1'b0;
        end else begin
            if (data_req &&
                (data_addr >= FORBIDDEN_LO) &&
                (data_addr < FORBIDDEN_HI))
                forbidden_requests_q <= forbidden_requests_q + 32'd1;
            if (dut.faultmask_q[0] &&
                (dut.current_exception == 9'b0) &&
                dut.mpu_high_priority_handler)
                invalid_faultmask_priority_q <= 1'b1;
            if (dut.faultmask_q[0])
                faultmask_seen_q <= 1'b1;
        end
    end

    assign forbidden_requests = forbidden_requests_q;
    assign r2 = dut.regfile.r2_q;
    assign r3 = dut.regfile.r3_q;
    assign r6 = dut.regfile.r6_q;
    assign r7 = dut.regfile.r7_q;
    assign r8 = dut.regfile.r8_q;
    assign r9 = dut.regfile.r9_q;
    assign r10 = dut.regfile.r10_q;
    assign memory_1018 = {
        memory.memory[16'h101B], memory.memory[16'h101A],
        memory.memory[16'h1019], memory.memory[16'h1018]
    };
    assign memory_101c = {
        memory.memory[16'h101F], memory.memory[16'h101E],
        memory.memory[16'h101D], memory.memory[16'h101C]
    };
    assign memory_1020 = {
        memory.memory[16'h1023], memory.memory[16'h1022],
        memory.memory[16'h1021], memory.memory[16'h1020]
    };
    assign current_exception = dut.current_exception;
    assign mpu_ctrl = {
        29'b0, dut.g_mpu.memory_protection_unit.privdefena_q,
        dut.g_mpu.memory_protection_unit.hfnmiena_q,
        dut.g_mpu.memory_protection_unit.enable_q
    };
    assign faultmask = dut.faultmask_q[0];
    assign faultmask_seen = faultmask_seen_q;
    assign invalid_faultmask_priority = invalid_faultmask_priority_q;

    always @(negedge clk) begin
        if ($test$plusargs("TRACE") && dut.instruction_accept)
            $display("TRACE %0s pc=%08h hw=%04h state=%0d pcnext=%08h ctrl=%02h fm=%b dex=%0d",
                     NAME, dut.instruction_pc, dut.instruction_hw1,
                     dut.core_state_q, dut.architectural_pc_q,
                     dut.control_q, dut.faultmask_q[0],
                     dut.current_exception);
        if ($test$plusargs("TRACE") && data_req)
            $display("TRACE %0s DATA we=%b addr=%08h wdata=%08h state=%0d",
                     NAME, data_we, data_addr, data_wdata,
                     dut.core_state_q);
        if ($test$plusargs("TRACE") && (dut.mpu_data_fault ||
                                        dut.ppb_unprivileged_write_fault))
            $display("TRACE %0s MPUFAULT pc=%08h addr=%08h write=%b state=%0d ppb=%b",
                     NAME, dut.instruction_pc,
                     dut.mpu_data_access_address, dut.mpu_data_write,
                     dut.core_state_q, dut.ppb_unprivileged_write_fault);
    end
endmodule

module tb_root_mpu_precision;
    reg clk;
    reg reset_n;
    integer cycle;
    integer failures;

    wire [31:0] multi_load_forbidden;
    wire [31:0] multi_store_forbidden;
    wire [31:0] dual_load_forbidden;
    wire [31:0] dual_store_forbidden;
    wire [31:0] cond_forbidden;
    wire [31:0] faultmask_forbidden;
    wire [31:0] unpriv_forbidden;

    wire [31:0] multi_load_r2;
    wire [31:0] multi_load_r3;
    wire [31:0] multi_load_r6;
    wire [31:0] multi_load_r7;
    wire [31:0] multi_load_r8;
    wire [31:0] multi_load_r9;
    wire [31:0] multi_load_r10;
    wire [31:0] multi_store_r2;
    wire [31:0] multi_store_r3;
    wire [31:0] multi_store_r6;
    wire [31:0] multi_store_r7;
    wire [31:0] multi_store_r8;
    wire [31:0] multi_store_r9;
    wire [31:0] multi_store_r10;
    wire [31:0] dual_load_r2;
    wire [31:0] dual_load_r3;
    wire [31:0] dual_load_r6;
    wire [31:0] dual_load_r7;
    wire [31:0] dual_load_r8;
    wire [31:0] dual_load_r9;
    wire [31:0] dual_load_r10;
    wire [31:0] dual_store_r2;
    wire [31:0] dual_store_r3;
    wire [31:0] dual_store_r6;
    wire [31:0] dual_store_r7;
    wire [31:0] dual_store_r8;
    wire [31:0] dual_store_r9;
    wire [31:0] dual_store_r10;
    wire [31:0] cond_r2;
    wire [31:0] cond_r3;
    wire [31:0] cond_r6;
    wire [31:0] cond_r7;
    wire [31:0] cond_r8;
    wire [31:0] cond_r9;
    wire [31:0] cond_r10;
    wire [31:0] faultmask_r2;
    wire [31:0] faultmask_r3;
    wire [31:0] faultmask_r6;
    wire [31:0] faultmask_r7;
    wire [31:0] faultmask_r8;
    wire [31:0] faultmask_r9;
    wire [31:0] faultmask_r10;
    wire [31:0] unpriv_r2;
    wire [31:0] unpriv_r3;
    wire [31:0] unpriv_r6;
    wire [31:0] unpriv_r7;
    wire [31:0] unpriv_r8;
    wire [31:0] unpriv_r9;
    wire [31:0] unpriv_r10;

    wire [31:0] multi_load_1018;
    wire [31:0] multi_load_101c;
    wire [31:0] multi_load_1020;
    wire [31:0] multi_store_1018;
    wire [31:0] multi_store_101c;
    wire [31:0] multi_store_1020;
    wire [31:0] dual_load_1018;
    wire [31:0] dual_load_101c;
    wire [31:0] dual_load_1020;
    wire [31:0] dual_store_1018;
    wire [31:0] dual_store_101c;
    wire [31:0] dual_store_1020;
    wire [31:0] cond_1018;
    wire [31:0] cond_101c;
    wire [31:0] cond_1020;
    wire [31:0] faultmask_1018;
    wire [31:0] faultmask_101c;
    wire [31:0] faultmask_1020;
    wire [31:0] unpriv_1018;
    wire [31:0] unpriv_101c;
    wire [31:0] unpriv_1020;

    wire [8:0]  multi_load_exception;
    wire [8:0]  multi_store_exception;
    wire [8:0]  dual_load_exception;
    wire [8:0]  dual_store_exception;
    wire [8:0]  cond_exception;
    wire [8:0]  faultmask_exception;
    wire [8:0]  unpriv_exception;
    wire [31:0] multi_load_ctrl;
    wire [31:0] multi_store_ctrl;
    wire [31:0] dual_load_ctrl;
    wire [31:0] dual_store_ctrl;
    wire [31:0] cond_ctrl;
    wire [31:0] faultmask_ctrl;
    wire [31:0] unpriv_ctrl;
    wire multi_load_faultmask;
    wire multi_store_faultmask;
    wire dual_load_faultmask;
    wire dual_store_faultmask;
    wire cond_faultmask;
    wire faultmask_faultmask;
    wire multi_load_faultmask_seen;
    wire multi_store_faultmask_seen;
    wire dual_load_faultmask_seen;
    wire dual_store_faultmask_seen;
    wire cond_faultmask_seen;
    wire faultmask_faultmask_seen;
    wire unpriv_faultmask_seen;
    wire unpriv_faultmask;
    wire multi_load_bad_priority;
    wire multi_store_bad_priority;
    wire dual_load_bad_priority;
    wire dual_store_bad_priority;
    wire cond_bad_priority;
    wire faultmask_bad_priority;
    wire unpriv_bad_priority;
    wire multi_load_lockup;
    wire multi_store_lockup;
    wire dual_load_lockup;
    wire dual_store_lockup;
    wire cond_lockup;
    wire faultmask_lockup;
    wire unpriv_lockup;
    wire multi_load_fault;
    wire multi_store_fault;
    wire dual_load_fault;
    wire dual_store_fault;
    wire cond_fault;
    wire faultmask_fault;
    wire unpriv_fault;

    mpu_precision_fixture #(
        .NAME("multi_load"),
        .INIT_FILE("tests/mpu_multi_load_fault.hex"),
        .FORBIDDEN_LO(32'h0000_1020),
        .FORBIDDEN_HI(32'h0000_1040)
    ) u_multi_load (
        .clk(clk), .reset_n(reset_n),
        .forbidden_requests(multi_load_forbidden),
        .r2(multi_load_r2), .r3(multi_load_r3),
        .r6(multi_load_r6), .r7(multi_load_r7),
        .r8(multi_load_r8), .r9(multi_load_r9),
        .r10(multi_load_r10),
        .memory_1018(multi_load_1018),
        .memory_101c(multi_load_101c),
        .memory_1020(multi_load_1020),
        .current_exception(multi_load_exception),
        .mpu_ctrl(multi_load_ctrl), .faultmask(multi_load_faultmask),
        .faultmask_seen(multi_load_faultmask_seen),
        .invalid_faultmask_priority(multi_load_bad_priority),
        .lockup(multi_load_lockup), .fault(multi_load_fault)
    );

    mpu_precision_fixture #(
        .NAME("multi_store"),
        .INIT_FILE("tests/mpu_multi_store_fault.hex"),
        .FORBIDDEN_LO(32'h0000_1020),
        .FORBIDDEN_HI(32'h0000_1040)
    ) u_multi_store (
        .clk(clk), .reset_n(reset_n),
        .forbidden_requests(multi_store_forbidden),
        .r2(multi_store_r2), .r3(multi_store_r3),
        .r6(multi_store_r6), .r7(multi_store_r7),
        .r8(multi_store_r8), .r9(multi_store_r9),
        .r10(multi_store_r10),
        .memory_1018(multi_store_1018),
        .memory_101c(multi_store_101c),
        .memory_1020(multi_store_1020),
        .current_exception(multi_store_exception),
        .mpu_ctrl(multi_store_ctrl), .faultmask(multi_store_faultmask),
        .faultmask_seen(multi_store_faultmask_seen),
        .invalid_faultmask_priority(multi_store_bad_priority),
        .lockup(multi_store_lockup), .fault(multi_store_fault)
    );

    mpu_precision_fixture #(
        .NAME("dual_load"),
        .INIT_FILE("tests/mpu_dual_load_fault.hex"),
        .FORBIDDEN_LO(32'h0000_1020),
        .FORBIDDEN_HI(32'h0000_1040)
    ) u_dual_load (
        .clk(clk), .reset_n(reset_n),
        .forbidden_requests(dual_load_forbidden),
        .r2(dual_load_r2), .r3(dual_load_r3),
        .r6(dual_load_r6), .r7(dual_load_r7),
        .r8(dual_load_r8), .r9(dual_load_r9),
        .r10(dual_load_r10),
        .memory_1018(dual_load_1018),
        .memory_101c(dual_load_101c),
        .memory_1020(dual_load_1020),
        .current_exception(dual_load_exception),
        .mpu_ctrl(dual_load_ctrl), .faultmask(dual_load_faultmask),
        .faultmask_seen(dual_load_faultmask_seen),
        .invalid_faultmask_priority(dual_load_bad_priority),
        .lockup(dual_load_lockup), .fault(dual_load_fault)
    );

    mpu_precision_fixture #(
        .NAME("dual_store"),
        .INIT_FILE("tests/mpu_dual_store_fault.hex"),
        .FORBIDDEN_LO(32'h0000_1020),
        .FORBIDDEN_HI(32'h0000_1040)
    ) u_dual_store (
        .clk(clk), .reset_n(reset_n),
        .forbidden_requests(dual_store_forbidden),
        .r2(dual_store_r2), .r3(dual_store_r3),
        .r6(dual_store_r6), .r7(dual_store_r7),
        .r8(dual_store_r8), .r9(dual_store_r9),
        .r10(dual_store_r10),
        .memory_1018(dual_store_1018),
        .memory_101c(dual_store_101c),
        .memory_1020(dual_store_1020),
        .current_exception(dual_store_exception),
        .mpu_ctrl(dual_store_ctrl), .faultmask(dual_store_faultmask),
        .faultmask_seen(dual_store_faultmask_seen),
        .invalid_faultmask_priority(dual_store_bad_priority),
        .lockup(dual_store_lockup), .fault(dual_store_fault)
    );

    mpu_precision_fixture #(
        .NAME("cond"),
        .INIT_FILE("tests/mpu_cond_fault.hex"),
        .FORBIDDEN_LO(32'h0000_1000),
        .FORBIDDEN_HI(32'h0000_1020)
    ) u_cond (
        .clk(clk), .reset_n(reset_n),
        .forbidden_requests(cond_forbidden),
        .r2(cond_r2), .r3(cond_r3),
        .r6(cond_r6), .r7(cond_r7),
        .r8(cond_r8), .r9(cond_r9), .r10(cond_r10),
        .memory_1018(cond_1018),
        .memory_101c(cond_101c),
        .memory_1020(cond_1020),
        .current_exception(cond_exception),
        .mpu_ctrl(cond_ctrl), .faultmask(cond_faultmask),
        .faultmask_seen(cond_faultmask_seen),
        .invalid_faultmask_priority(cond_bad_priority),
        .lockup(cond_lockup), .fault(cond_fault)
    );

    mpu_precision_fixture #(
        .NAME("faultmask"),
        .INIT_FILE("tests/mpu_faultmask.hex"),
        .FORBIDDEN_LO(32'h0000_1000),
        .FORBIDDEN_HI(32'h0000_1020)
    ) u_faultmask (
        .clk(clk), .reset_n(reset_n),
        .forbidden_requests(faultmask_forbidden),
        .r2(faultmask_r2), .r3(faultmask_r3),
        .r6(faultmask_r6), .r7(faultmask_r7),
        .r8(faultmask_r8), .r9(faultmask_r9),
        .r10(faultmask_r10),
        .memory_1018(faultmask_1018),
        .memory_101c(faultmask_101c),
        .memory_1020(faultmask_1020),
        .current_exception(faultmask_exception),
        .mpu_ctrl(faultmask_ctrl), .faultmask(faultmask_faultmask),
        .faultmask_seen(faultmask_faultmask_seen),
        .invalid_faultmask_priority(faultmask_bad_priority),
        .lockup(faultmask_lockup), .fault(faultmask_fault)
    );

    mpu_precision_fixture #(
        .NAME("unpriv"),
        .INIT_FILE("tests/mpu_unpriv_ppb.hex"),
        .FORBIDDEN_LO(32'h0000_1000),
        .FORBIDDEN_HI(32'h0000_1020)
    ) u_unpriv (
        .clk(clk), .reset_n(reset_n),
        .forbidden_requests(unpriv_forbidden),
        .r2(unpriv_r2), .r3(unpriv_r3),
        .r6(unpriv_r6), .r7(unpriv_r7),
        .r8(unpriv_r8), .r9(unpriv_r9), .r10(unpriv_r10),
        .memory_1018(unpriv_1018),
        .memory_101c(unpriv_101c),
        .memory_1020(unpriv_1020),
        .current_exception(unpriv_exception),
        .mpu_ctrl(unpriv_ctrl), .faultmask(unpriv_faultmask),
        .faultmask_seen(unpriv_faultmask_seen),
        .invalid_faultmask_priority(unpriv_bad_priority),
        .lockup(unpriv_lockup), .fault(unpriv_fault)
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
        cycle = 0;
        failures = 0;
        repeat (5) @(posedge clk);
        reset_n = 1'b1;
    end

    always @(negedge clk) begin
        if (reset_n) begin
            cycle = cycle + 1;
            if (cycle == 2000) begin
                expect_word(32'h0000_0055, multi_load_r7,
                            "multi-load handler marker");
                expect_word(32'h1111_1111, multi_load_r8,
                            "multi-load first allowed word");
                expect_word(32'h2222_2222, multi_load_r9,
                            "multi-load second allowed word");
                expect_word(32'h0000_0000, multi_load_r10,
                            "multi-load denied word not consumed");
                expect_word(32'h0000_0000, multi_load_forbidden,
                            "no LDM request in denied region");
                expect_word(9'd3, multi_load_exception,
                            "multi-load HardFault");

                expect_word(32'h0000_0055, multi_store_r7,
                            "multi-store handler marker");
                expect_word(32'h5566_7788, multi_store_1018,
                            "multi-store first allowed word");
                expect_word(32'h99AA_BBCC, multi_store_101c,
                            "multi-store second allowed word");
                expect_word(32'h3333_3333, multi_store_1020,
                            "multi-store denied word unchanged");
                expect_word(32'h0000_0000, multi_store_forbidden,
                            "no STM request in denied region");
                expect_word(9'd3, multi_store_exception,
                            "multi-store HardFault");

                expect_word(32'h0000_0055, dual_load_r7,
                            "dual-load handler marker");
                expect_word(32'h4444_4444, dual_load_r2,
                            "dual-load first allowed word");
                expect_word(32'h0000_0000, dual_load_r3,
                            "dual-load denied word not consumed");
                expect_word(32'h0000_0000, dual_load_forbidden,
                            "no second LDRD request in denied region");
                expect_word(9'd3, dual_load_exception,
                            "dual-load HardFault");

                expect_word(32'h0000_0055, dual_store_r7,
                            "dual-store handler marker");
                expect_word(32'hCAFE_BABE, dual_store_101c,
                            "dual-store first allowed word");
                expect_word(32'h5555_5555, dual_store_1020,
                            "dual-store denied word unchanged");
                expect_word(32'h0000_0000, dual_store_forbidden,
                            "no second STRD request in denied region");
                expect_word(9'd3, dual_store_exception,
                            "dual-store HardFault");

                expect_word(32'h0000_0031, cond_r6,
                            "false conditional load continued");
                expect_word(32'h0000_0055, cond_r7,
                            "true conditional load faulted");
                expect_word(32'h0000_0000, cond_forbidden,
                            "conditional loads issued no denied request");
                expect_word(9'd3, cond_exception,
                            "conditional-load HardFault");

                expect_word(32'h0000_0055, faultmask_r7,
                            "FAULTMASK denied load faulted");
                expect_word(32'h0000_0001, faultmask_faultmask_seen,
                            "FAULTMASK exercised");
                expect_word(32'h0000_0000, faultmask_faultmask,
                            "FAULTMASK cleared before denied access");
                expect_word(32'h0000_0000, faultmask_bad_priority,
                            "FAULTMASK is not HFNMIENA high-priority state");
                expect_word(32'h0000_0000, faultmask_forbidden,
                            "FAULTMASK access did not reach denied memory");
                expect_word(9'd3, faultmask_exception,
                            "FAULTMASK HardFault");

                expect_word(32'h0000_0055, unpriv_r7,
                            "unprivileged PPB store HardFault");
                expect_word(32'h0000_0000, unpriv_r6,
                            "unprivileged PPB path stopped before marker");
                expect_word(32'h0000_0005, unpriv_ctrl,
                            "MPU_CTRL unchanged by unprivileged store");
                expect_word(9'd3, unpriv_exception,
                            "unprivileged PPB store fault");

                expect_word(32'h0000_0000,
                            {31'b0, multi_load_lockup} +
                            {31'b0, multi_store_lockup} +
                            {31'b0, dual_load_lockup} +
                            {31'b0, dual_store_lockup} +
                            {31'b0, cond_lockup} +
                            {31'b0, faultmask_lockup} +
                            {31'b0, unpriv_lockup},
                            "MPU precision cases not in lockup");

                if (failures == 0)
                    $display("PASS: MPU precision (multi, dual, condition, FAULTMASK, PPB)");
                else
                    $display("FAIL: MPU precision (%0d failures)",
                             failures);
                $finish;
            end
        end
    end
endmodule
