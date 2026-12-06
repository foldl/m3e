`timescale 1ns/1ps

module memmanage_fixture #(
    parameter NAME = "",
    parameter INIT_FILE = "",
    parameter [31:0] FORBIDDEN_DATA_LO = 32'hFFFF_FFFF,
    parameter [31:0] FORBIDDEN_DATA_HI = 32'h0000_0000,
    parameter [31:0] FORBIDDEN_FETCH_LO = 32'hFFFF_FFFF,
    parameter [31:0] FORBIDDEN_FETCH_HI = 32'h0000_0000
) (
    input  wire        clk,
    input  wire        reset_n,
    output wire [31:0] forbidden_data_requests,
    output wire [31:0] forbidden_fetch_requests,
    output wire [31:0] r1,
    output wire [31:0] r2,
    output wire [31:0] r7,
    output wire [8:0]  current_exception,
    output wire [31:0] cfsr,
    output wire [31:0] hfsr,
    output wire [31:0] mmfar,
    output wire [31:0] shcsr,
    output wire [31:0] memory_1018,
    output wire [31:0] memory_101c,
    output wire [31:0] memory_1020,
    output wire        lockup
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
    wire        fault;
    wire        core_halted;
    wire        core_retired;
    wire        core_reg_ready;
    wire [31:0] core_reg_read_data;

    reg [31:0] forbidden_data_requests_q;
    reg [31:0] forbidden_fetch_requests_q;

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
            forbidden_data_requests_q <= 32'b0;
            forbidden_fetch_requests_q <= 32'b0;
        end else begin
            if (data_req &&
                (data_addr >= FORBIDDEN_DATA_LO) &&
                (data_addr < FORBIDDEN_DATA_HI))
                forbidden_data_requests_q <=
                    forbidden_data_requests_q + 32'd1;
            if (instr_req &&
                (instr_addr >= FORBIDDEN_FETCH_LO) &&
                (instr_addr < FORBIDDEN_FETCH_HI))
                forbidden_fetch_requests_q <=
                    forbidden_fetch_requests_q + 32'd1;
        end
    end

    assign forbidden_data_requests = forbidden_data_requests_q;
    assign forbidden_fetch_requests = forbidden_fetch_requests_q;
    assign r1 = dut.regfile.r1_q;
    assign r2 = dut.regfile.r2_q;
    assign r7 = dut.regfile.r7_q;
    assign current_exception = dut.current_exception;
    assign cfsr = dut.scs_cfsr;
    assign hfsr = dut.system_control.hfsr_q;
    assign mmfar = dut.system_control.mmfar_q;
    assign shcsr = dut.scs_shcsr;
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

    always @(negedge clk) begin
        if ($test$plusargs("TRACE") && dut.instruction_accept)
            $display("TRACE %0s pc=%08h hw=%04h state=%0d exc=%0d mm=%b hf=%b r3=%08h r4=%08h sp=%08h",
                     NAME, dut.instruction_pc, dut.instruction_hw1,
                     dut.core_state_q, dut.current_exception,
                     dut.scs_memfault_pending,
                     dut.scs_hardfault_pending,
                     dut.regfile.r3_q, dut.regfile.r4_q,
                     dut.regfile.sp_main_q);
        if ($test$plusargs("TRACE") && (dut.mpu_data_fault ||
                                        dut.mpu_instruction_fault))
            $display("TRACE %0s MPUFAULT pc=%08h addr=%08h dfault=%b ifault=%b enabled=%b shpr1=%08h grp=%0d pri=%02h exec=%0d set=%b esc=%b sel=%b/%0d state=%0d arch=%08h",
                     NAME, dut.instruction_pc,
                     dut.mpu_instruction_fault ? dut.fetch_instr_addr :
                                                 dut.mpu_data_access_address,
                     dut.mpu_data_fault,
                     dut.mpu_instruction_fault, dut.scs_shcsr[16],
                     dut.scs_shpr1, dut.scs_priority_group,
                     dut.memfault_priority, dut.memfault_execution_priority,
                     dut.scs_memfault_set, dut.memfault_escalate,
                     dut.exception_select_valid,
                     dut.exception_select_number, dut.core_state_q,
                     dut.architectural_pc_q);
    end
endmodule

module tb_root_memmanage;
    reg clk;
    reg reset_n;
    integer cycle;
    integer failures;

    wire [31:0] data_data_req;
    wire [31:0] disabled_data_req;
    wire [31:0] instr_data_req;
    wire [31:0] basemask_data_req;
    wire [31:0] priority_data_req;
    wire [31:0] multibeat_data_req;
    wire [31:0] data_fetch_req;
    wire [31:0] disabled_fetch_req;
    wire [31:0] instr_fetch_req;
    wire [31:0] basemask_fetch_req;
    wire [31:0] priority_fetch_req;
    wire [31:0] multibeat_fetch_req;

    wire [31:0] data_r1;
    wire [31:0] data_r2;
    wire [31:0] data_r7;
    wire [31:0] disabled_r1;
    wire [31:0] disabled_r2;
    wire [31:0] disabled_r7;
    wire [31:0] instr_r1;
    wire [31:0] instr_r2;
    wire [31:0] instr_r7;
    wire [31:0] basemask_r1;
    wire [31:0] basemask_r2;
    wire [31:0] basemask_r7;
    wire [31:0] priority_r1;
    wire [31:0] priority_r2;
    wire [31:0] priority_r7;
    wire [31:0] multibeat_r1;
    wire [31:0] multibeat_r2;
    wire [31:0] multibeat_r7;

    wire [8:0] data_exception;
    wire [8:0] disabled_exception;
    wire [8:0] instr_exception;
    wire [8:0] basemask_exception;
    wire [8:0] priority_exception;
    wire [8:0] multibeat_exception;
    wire [31:0] data_cfsr;
    wire [31:0] disabled_cfsr;
    wire [31:0] instr_cfsr;
    wire [31:0] basemask_cfsr;
    wire [31:0] priority_cfsr;
    wire [31:0] multibeat_cfsr;
    wire [31:0] data_hfsr;
    wire [31:0] disabled_hfsr;
    wire [31:0] instr_hfsr;
    wire [31:0] basemask_hfsr;
    wire [31:0] priority_hfsr;
    wire [31:0] multibeat_hfsr;
    wire [31:0] data_mmfar;
    wire [31:0] disabled_mmfar;
    wire [31:0] instr_mmfar;
    wire [31:0] basemask_mmfar;
    wire [31:0] priority_mmfar;
    wire [31:0] multibeat_mmfar;
    wire [31:0] data_shcsr;
    wire [31:0] disabled_shcsr;
    wire [31:0] instr_shcsr;
    wire [31:0] basemask_shcsr;
    wire [31:0] priority_shcsr;
    wire [31:0] multibeat_shcsr;
    wire [31:0] multibeat_1018;
    wire [31:0] multibeat_101c;
    wire [31:0] multibeat_1020;
    wire data_lockup;
    wire disabled_lockup;
    wire instr_lockup;
    wire basemask_lockup;
    wire priority_lockup;
    wire multibeat_lockup;

    memmanage_fixture #(
        .NAME("data"),
        .INIT_FILE("tests/memmanage_data.hex"),
        .FORBIDDEN_DATA_LO(32'h0000_1000),
        .FORBIDDEN_DATA_HI(32'h0000_1040)
    ) u_data (
        .clk(clk), .reset_n(reset_n),
        .forbidden_data_requests(data_data_req),
        .forbidden_fetch_requests(data_fetch_req),
        .r1(data_r1), .r2(data_r2), .r7(data_r7),
        .current_exception(data_exception),
        .cfsr(data_cfsr), .hfsr(data_hfsr), .mmfar(data_mmfar),
        .shcsr(data_shcsr),
        .memory_1018(), .memory_101c(), .memory_1020(),
        .lockup(data_lockup)
    );

    memmanage_fixture #(
        .NAME("disabled"),
        .INIT_FILE("tests/memmanage_disabled.hex"),
        .FORBIDDEN_DATA_LO(32'h0000_1000),
        .FORBIDDEN_DATA_HI(32'h0000_1040)
    ) u_disabled (
        .clk(clk), .reset_n(reset_n),
        .forbidden_data_requests(disabled_data_req),
        .forbidden_fetch_requests(disabled_fetch_req),
        .r1(disabled_r1), .r2(disabled_r2), .r7(disabled_r7),
        .current_exception(disabled_exception),
        .cfsr(disabled_cfsr), .hfsr(disabled_hfsr),
        .mmfar(disabled_mmfar), .shcsr(disabled_shcsr),
        .memory_1018(), .memory_101c(), .memory_1020(),
        .lockup(disabled_lockup)
    );

    memmanage_fixture #(
        .NAME("instr"),
        .INIT_FILE("tests/memmanage_instr.hex"),
        .FORBIDDEN_FETCH_LO(32'h0000_0400),
        .FORBIDDEN_FETCH_HI(32'h0000_0800)
    ) u_instr (
        .clk(clk), .reset_n(reset_n),
        .forbidden_data_requests(instr_data_req),
        .forbidden_fetch_requests(instr_fetch_req),
        .r1(instr_r1), .r2(instr_r2), .r7(instr_r7),
        .current_exception(instr_exception),
        .cfsr(instr_cfsr), .hfsr(instr_hfsr), .mmfar(instr_mmfar),
        .shcsr(instr_shcsr),
        .memory_1018(), .memory_101c(), .memory_1020(),
        .lockup(instr_lockup)
    );

    memmanage_fixture #(
        .NAME("basemask"),
        .INIT_FILE("tests/memmanage_basemask.hex"),
        .FORBIDDEN_DATA_LO(32'h0000_1000),
        .FORBIDDEN_DATA_HI(32'h0000_1040)
    ) u_basemask (
        .clk(clk), .reset_n(reset_n),
        .forbidden_data_requests(basemask_data_req),
        .forbidden_fetch_requests(basemask_fetch_req),
        .r1(basemask_r1), .r2(basemask_r2), .r7(basemask_r7),
        .current_exception(basemask_exception),
        .cfsr(basemask_cfsr), .hfsr(basemask_hfsr),
        .mmfar(basemask_mmfar), .shcsr(basemask_shcsr),
        .memory_1018(), .memory_101c(), .memory_1020(),
        .lockup(basemask_lockup)
    );

    memmanage_fixture #(
        .NAME("priority"),
        .INIT_FILE("tests/memmanage_priority.hex"),
        .FORBIDDEN_DATA_LO(32'h0000_1000),
        .FORBIDDEN_DATA_HI(32'h0000_1040)
    ) u_priority (
        .clk(clk), .reset_n(reset_n),
        .forbidden_data_requests(priority_data_req),
        .forbidden_fetch_requests(priority_fetch_req),
        .r1(priority_r1), .r2(priority_r2), .r7(priority_r7),
        .current_exception(priority_exception),
        .cfsr(priority_cfsr), .hfsr(priority_hfsr),
        .mmfar(priority_mmfar), .shcsr(priority_shcsr),
        .memory_1018(), .memory_101c(), .memory_1020(),
        .lockup(priority_lockup)
    );

    memmanage_fixture #(
        .NAME("multibeat"),
        .INIT_FILE("tests/memmanage_multibeat.hex"),
        .FORBIDDEN_DATA_LO(32'h0000_1020),
        .FORBIDDEN_DATA_HI(32'h0000_1040)
    ) u_multibeat (
        .clk(clk), .reset_n(reset_n),
        .forbidden_data_requests(multibeat_data_req),
        .forbidden_fetch_requests(multibeat_fetch_req),
        .r1(multibeat_r1), .r2(multibeat_r2), .r7(multibeat_r7),
        .current_exception(multibeat_exception),
        .cfsr(multibeat_cfsr), .hfsr(multibeat_hfsr),
        .mmfar(multibeat_mmfar), .shcsr(multibeat_shcsr),
        .memory_1018(multibeat_1018),
        .memory_101c(multibeat_101c),
        .memory_1020(multibeat_1020),
        .lockup(multibeat_lockup)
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
            if (cycle == 3000) begin
                expect_word(32'h0000_0055, data_r7,
                            "enabled vector-4 handler");
                expect_word(9'd4, data_exception, "enabled IPSR");
                expect_word(32'h0000_0082, data_cfsr,
                            "enabled CFSR DACCVIOL+MMARVALID");
                expect_word(32'h0000_0000, data_hfsr,
                            "enabled HFSR no FORCED");
                expect_word(32'h0000_1000, data_mmfar,
                            "enabled scalar MMFAR");
                expect_word(32'h0000_0001, data_shcsr & 32'h2001,
                            "enabled SHCSR active");

                expect_word(32'h0000_0055, disabled_r7,
                            "disabled HardFault handler");
                expect_word(9'd3, disabled_exception, "disabled IPSR");
                expect_word(32'h0000_0082, disabled_cfsr,
                            "disabled CFSR DACCVIOL+MMARVALID");
                expect_word(32'h4000_0000, disabled_hfsr & 32'h4000_0000,
                            "disabled HFSR FORCED");
                expect_word(32'h0000_1000, disabled_mmfar,
                            "disabled scalar MMFAR");
                expect_word(32'h0000_0000, disabled_shcsr & 32'h2001,
                            "disabled no MemManage state");

                expect_word(32'h0000_0055, instr_r7,
                            "instruction vector-4 handler");
                expect_word(9'd4, instr_exception, "instruction IPSR");
                expect_word(32'h0000_0001, instr_cfsr & 32'h0000_0081,
                            "instruction IACCVIOL only");
                expect_word(32'h0000_0000, instr_hfsr,
                            "instruction no HFSR FORCED");
                expect_word(32'h0000_0001, instr_shcsr & 32'h2001,
                            "instruction SHCSR active");
                expect_word(32'h0000_0000, instr_fetch_req,
                            "XN fetch blocked before memory");

                expect_word(32'h0000_0055, basemask_r7,
                            "BASEPRI HardFault handler");
                expect_word(9'd3, basemask_exception, "BASEPRI IPSR");
                expect_word(32'h0000_0082, basemask_cfsr,
                            "BASEPRI CFSR status");
                expect_word(32'h4000_0000,
                            basemask_hfsr & 32'h4000_0000,
                            "BASEPRI HFSR FORCED");
                expect_word(32'h0000_1000, basemask_mmfar,
                            "BASEPRI MMFAR");

                expect_word(32'h0000_0055, priority_r7,
                            "higher-priority MemManage handler");
                expect_word(9'd4, priority_exception,
                            "higher-priority IPSR");
                expect_word(32'h0000_0082, priority_cfsr,
                            "higher-priority CFSR");
                expect_word(32'h0000_0000, priority_hfsr,
                            "higher-priority no FORCED");
                expect_word(32'h0000_1000, priority_mmfar,
                            "higher-priority MMFAR");
                expect_word(32'h0000_0001, priority_shcsr & 32'h2001,
                            "higher-priority SHCSR active");

                expect_word(32'h0000_0055, multibeat_r7,
                            "later-beat vector-4 handler");
                expect_word(9'd4, multibeat_exception,
                            "later-beat IPSR");
                expect_word(32'h0000_0082, multibeat_cfsr,
                            "later-beat CFSR");
                expect_word(32'h0000_0000, multibeat_hfsr,
                            "later-beat no FORCED");
                expect_word(32'h0000_1020, multibeat_mmfar,
                            "later-beat MMFAR");
                expect_word(32'h0000_0001, multibeat_shcsr & 32'h2001,
                            "later-beat SHCSR active");
                expect_word(32'h5566_7788, multibeat_1018,
                            "earlier STMDB beat completed");
                expect_word(32'h99AA_BBCC, multibeat_101c,
                            "middle STMDB beat completed");
                expect_word(32'h3333_3333, multibeat_1020,
                            "faulting STMDB beat rejected");

                expect_word(32'h0000_0000,
                            data_data_req + disabled_data_req +
                            instr_data_req + basemask_data_req +
                            priority_data_req + multibeat_data_req,
                            "rejected data beats reached memory");
                expect_word(32'h0000_0000,
                            {31'b0, data_lockup} +
                            {31'b0, disabled_lockup} +
                            {31'b0, instr_lockup} +
                            {31'b0, basemask_lockup} +
                            {31'b0, priority_lockup} +
                            {31'b0, multibeat_lockup},
                            "MemManage tests entered lockup");

                if (failures == 0)
                    $display("PASS: precise MemManage delivery");
                else
                    $display("FAIL: precise MemManage delivery (%0d failures)",
                             failures);
                $finish;
            end
        end
    end
endmodule
