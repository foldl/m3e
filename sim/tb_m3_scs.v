`timescale 1ns/1ps

module tb_m3_scs;
    reg         clk;
    reg         reset_n;
    reg  [15:0] irq;
    reg         write_enable;
    reg  [11:0] register_offset;
    reg  [31:0] write_data;
    reg  [3:0]  write_strobes;
    wire [31:0] read_data;
    reg  [8:0]  current_exception;
    reg         exception_enter_enable;
    reg  [8:0]  exception_enter_number;
    reg         exception_exit_enable;
    reg  [8:0]  exception_exit_number;
    reg         svcall_set;
    reg         hardfault_set;
    reg  [31:0] cfsr_set;
    reg  [31:0] hfsr_set;
    reg         memfault_set;
    reg  [31:0] mmfar_set_value;
    reg         mmfar_set_valid;
    reg         mmfar_valid_clear;
    wire [31:0] vtor;
    wire [31:0] shpr1;
    wire [31:0] shpr2;
    wire [31:0] shpr3;
    wire [31:0] shcsr;
    wire [31:0] cfsr;
    wire [31:0] ccr;
    wire [2:0]  priority_group;
    wire        nmi_pending;
    wire        hardfault_pending;
    wire        memfault_pending;
    wire        svcall_pending;
    wire        pendsv_pending;
    wire        systick_pending;
    wire [15:0] enabled_irq;
    wire [15:0] pending_irq;
    wire [15:0] active_irq;
    wire [127:0] irq_priority_flat;
    wire        sysresetreq;
    wire        vectreset;
    wire        processor_reset;
    wire        sleeponexit;
    wire        sleepdeep;
    wire [23:0] systick_current;

    integer failures;
    reg [31:0] saved_read;

    m3_scs dut (
        .clk(clk),
        .reset_n(reset_n),
        .irq(irq),
        .write_enable(write_enable),
        .register_offset(register_offset),
        .write_data(write_data),
        .write_strobes(write_strobes),
        .read_data(read_data),
        .current_exception(current_exception),
        .exception_enter_enable(exception_enter_enable),
        .exception_enter_number(exception_enter_number),
        .exception_exit_enable(exception_exit_enable),
        .exception_exit_number(exception_exit_number),
        .svcall_set(svcall_set),
        .hardfault_set(hardfault_set),
        .cfsr_set(cfsr_set),
        .hfsr_set(hfsr_set),
        .memfault_set(memfault_set),
        .mmfar_set_value(mmfar_set_value),
        .mmfar_set_valid(mmfar_set_valid),
        .mmfar_valid_clear(mmfar_valid_clear),
        .vtor(vtor),
        .shpr1(shpr1),
        .shpr2(shpr2),
        .shpr3(shpr3),
        .shcsr(shcsr),
        .cfsr(cfsr),
        .ccr(ccr),
        .priority_group(priority_group),
        .nmi_pending(nmi_pending),
        .hardfault_pending(hardfault_pending),
        .memfault_pending(memfault_pending),
        .svcall_pending(svcall_pending),
        .pendsv_pending(pendsv_pending),
        .systick_pending(systick_pending),
        .enabled_irq(enabled_irq),
        .pending_irq(pending_irq),
        .active_irq(active_irq),
        .irq_priority_flat(irq_priority_flat),
        .sysresetreq(sysresetreq),
        .vectreset(vectreset),
        .processor_reset(processor_reset),
        .sleeponexit(sleeponexit),
        .sleepdeep(sleepdeep),
        .systick_current(systick_current)
    );

    always #5 clk = ~clk;

    task check_word;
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

    task scs_write;
        input [11:0] offset;
        input [31:0] value;
        begin
            @(negedge clk);
            register_offset = offset;
            write_data = value;
            write_strobes = 4'hF;
            write_enable = 1'b1;
            @(negedge clk);
            write_enable = 1'b0;
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        irq = 16'b0;
        write_enable = 1'b0;
        register_offset = 12'b0;
        write_data = 32'b0;
        write_strobes = 4'b0;
        current_exception = 9'b0;
        exception_enter_enable = 1'b0;
        exception_enter_number = 9'b0;
        exception_exit_enable = 1'b0;
        exception_exit_number = 9'b0;
        svcall_set = 1'b0;
        hardfault_set = 1'b0;
        cfsr_set = 32'b0;
        hfsr_set = 32'b0;
        memfault_set = 1'b0;
        mmfar_set_value = 32'b0;
        mmfar_set_valid = 1'b0;
        mmfar_valid_clear = 1'b0;
        failures = 0;

        repeat (2) @(negedge clk);
        reset_n = 1'b1;

        register_offset = 12'hD00;
        #1 check_word(32'h410F_C231, read_data, "CPUID");
        register_offset = 12'hD14;
        #1 check_word(32'h0000_0200, read_data, "CCR reset");

        scs_write(12'hD08, 32'h2000_0001);
        #1 check_word(32'h2000_0000, vtor, "VTOR alignment");

        scs_write(12'hD0C, 32'h0000_0004);
        #1 check_word(32'h0000_0000, sysresetreq, "bad AIRCR key ignored");
        scs_write(12'hD0C, 32'h05FA_0004);
        #1 check_word(32'h0000_0001, sysresetreq, "AIRCR reset request");
        #1 check_word(32'h0000_0001, processor_reset,
                      "SYSRESETREQ drives processor reset");
        @(negedge clk);
        #1 check_word(32'h0000_0000, sysresetreq,
                      "SYSRESETREQ self-clears");
        #1 check_word(32'h0000_0000, processor_reset,
                      "processor reset self-clears");
        #1 check_word(32'h0000_0000, vtor,
                      "SYSRESETREQ clears VTOR");

        scs_write(12'hD08, 32'h2000_1001);
        scs_write(12'hD0C, 32'h05FA_0001);
        #1 check_word(32'h0000_0001, vectreset,
                      "AIRCR VECTRESET request");
        #1 check_word(32'h0000_0001, processor_reset,
                      "VECTRESET drives processor reset");
        #1 check_word(32'h0000_0000, sysresetreq,
                      "VECTRESET does not request SYSRESETREQ");
        @(negedge clk);
        #1 check_word(32'h0000_0000, vectreset,
                      "VECTRESET self-clears");
        #1 check_word(32'h0000_0000, processor_reset,
                      "processor reset self-clears after VECTRESET");
        #1 check_word(32'h2000_1000, vtor,
                      "VECTRESET preserves SCS state");
        scs_write(12'hD08, 32'h0000_0000);

        scs_write(12'h100, 32'h0000_0005);
        #1 check_word(32'h0000_0005, enabled_irq, "NVIC enable through SCS");

        @(negedge clk);
        irq = 16'h0001;
        @(negedge clk);
        irq = 16'b0;
        if (!pending_irq[0]) begin
            $display("FAIL: SCS did not capture IRQ0");
            failures = failures + 1;
        end

        svcall_set = 1'b1;
        @(negedge clk);
        svcall_set = 1'b0;
        if (!svcall_pending) begin
            $display("FAIL: SVC pending not set");
            failures = failures + 1;
        end

        cfsr_set = 32'h0000_0100;
        @(negedge clk);
        cfsr_set = 32'b0;
        register_offset = 12'hD28;
        #1 check_word(32'h0000_0100, read_data, "CFSR set");
        scs_write(12'hD28, 32'h0000_0100);
        #1 check_word(32'h0000_0000, read_data, "CFSR write-one-clear");

        scs_write(12'hD24, 32'h0007_0000);
        #1 check_word(32'h0007_0000, shcsr, "SHCSR enables");

        @(negedge clk);
        memfault_set = 1'b1;
        @(negedge clk);
        memfault_set = 1'b0;
        if (!memfault_pending || !shcsr[13]) begin
            $display("FAIL: MemManage pending state");
            failures = failures + 1;
        end
        register_offset = 12'hD04;
        #1 check_word(32'h0000_0004, {23'b0, read_data[20:12]},
                      "ICSR VECTPENDING MemManage");

        current_exception = 9'd4;
        @(negedge clk);
        exception_enter_enable = 1'b1;
        exception_enter_number = 9'd4;
        @(negedge clk);
        exception_enter_enable = 1'b0;
        exception_enter_number = 9'b0;
        if (memfault_pending || !shcsr[0]) begin
            $display("FAIL: MemManage pending/active transition");
            failures = failures + 1;
        end

        exception_exit_enable = 1'b1;
        exception_exit_number = 9'd4;
        @(negedge clk);
        exception_exit_enable = 1'b0;
        exception_exit_number = 9'b0;
        current_exception = 9'b0;
        if (shcsr[0]) begin
            $display("FAIL: MemManage active did not clear on exit");
            failures = failures + 1;
        end

        cfsr_set = 32'h0000_0002;
        mmfar_set_value = 32'h0000_1020;
        mmfar_set_valid = 1'b1;
        @(negedge clk);
        cfsr_set = 32'b0;
        mmfar_set_valid = 1'b0;
        register_offset = 12'hD28;
        #1 check_word(32'h0000_0082, cfsr,
                      "MMFAR valid and DACCVIOL");
        register_offset = 12'hD34;
        #1 check_word(32'h0000_1020, read_data, "MMFAR capture");

        cfsr_set = 32'h0000_0001;
        mmfar_valid_clear = 1'b1;
        @(negedge clk);
        cfsr_set = 32'b0;
        mmfar_valid_clear = 1'b0;
        #1 check_word(32'h0000_0083, cfsr,
                      "IACCVIOL clears MMARVALID");

        if (failures == 0)
            $display("PASS: m3_scs");
        else
            $display("FAIL: m3_scs (%0d failures)", failures);
        $finish;
    end
endmodule
