`timescale 1ns/1ps

module tb_root_debug;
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

    wire        core_halted;
    wire        core_retired;
    wire        core_reg_ready;
    wire [31:0] core_reg_read_data;
    wire        halt_request;
    wire        resume_request;
    wire        step_request;
    wire        reg_access_valid;
    wire        reg_access_write;
    wire [6:0]  reg_selector;
    wire [31:0] reg_write_data;
    wire        debug_enable;
    wire        trace_enable;
    wire [10:0] vector_catch;
    wire        debug_event_valid;

    reg         psel;
    reg         penable;
    reg         pwrite;
    reg  [31:0] paddr;
    reg  [31:0] pwdata;
    reg  [3:0]  pstrb;
    wire        pready;
    wire [31:0] prdata;
    wire        pslverr;

    integer cycle;
    integer failures;
    integer wait_count;
    reg [31:0] read_value;
    reg        read_error;
    reg [31:0] halted_r0;
    reg [31:0] halted_pc;

    cortex_m3_core core (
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
        .debug_halt_request(halt_request),
        .debug_resume_request(resume_request),
        .debug_step_request(step_request),
        .debug_reg_access_valid(reg_access_valid),
        .debug_reg_access_write(reg_access_write),
        .debug_reg_selector(reg_selector),
        .debug_reg_write_data(reg_write_data),
        .debug_enable(debug_enable),
        .debug_trace_enable(trace_enable),
        .debug_vector_catch(vector_catch),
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
        .debug_event_valid(debug_event_valid),
        .sleep(sleep),
        .lockup(lockup),
        .fault(fault),
        .core_halted(core_halted),
        .core_retired(core_retired),
        .core_reg_ready(core_reg_ready),
        .core_reg_read_data(core_reg_read_data)
    );

    m3_debug_unit debug (
        .clk(clk),
        .reset_n(reset_n),
        .paddr(paddr),
        .pwdata(pwdata),
        .psel(psel),
        .penable(penable),
        .pwrite(pwrite),
        .pstrb(pstrb),
        .pready(pready),
        .prdata(prdata),
        .pslverr(pslverr),
        .core_halted(core_halted),
        .core_lockup(lockup),
        .core_sleep(sleep),
        .core_retire(core_retired),
        .core_reg_ready(core_reg_ready),
        .core_reg_data(core_reg_read_data),
        .debug_event_valid(debug_event_valid),
        .halt_request(halt_request),
        .resume_request(resume_request),
        .step_request(step_request),
        .reg_access_valid(reg_access_valid),
        .reg_access_write(reg_access_write),
        .reg_selector(reg_selector),
        .reg_write_data(reg_write_data),
        .debug_enable(debug_enable),
        .trace_enable(trace_enable),
        .vector_catch(vector_catch)
    );

    m3_memory_model #(
        .MEM_BYTES(32'd65536),
        .INSTR_WAIT_CYCLES(32'd0),
        .DATA_WAIT_CYCLES(32'd0),
        .INIT_FILE("tests/debug_halt.hex")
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

    always @(negedge clk) begin
        if ($test$plusargs("TRACE") && reset_n)
            $display("TRACE halt_req=%b halted=%b step_req=%b apb=%b/%b paddr=%08h ireq=%b pc=%08h",
                     halt_request, core_halted, step_request,
                     psel, penable, paddr, instr_req,
                     core.instruction_pc);
    end

    task apb_write;
        input [11:0] address;
        input [31:0] data;
        begin
            @(negedge clk);
            psel = 1'b1;
            penable = 1'b0;
            pwrite = 1'b1;
            paddr = {20'b0, address};
            pwdata = data;
            pstrb = 4'hF;
            @(negedge clk);
            penable = 1'b1;
            @(negedge clk);
            psel = 1'b0;
            penable = 1'b0;
            pwrite = 1'b0;
        end
    endtask

    task apb_read;
        input [11:0] address;
        output [31:0] data;
        output error;
        begin
            @(negedge clk);
            psel = 1'b1;
            penable = 1'b0;
            pwrite = 1'b0;
            paddr = {20'b0, address};
            pwdata = 32'b0;
            pstrb = 4'b0;
            @(negedge clk);
            penable = 1'b1;
            #1;
            data = prdata;
            error = pslverr;
            @(negedge clk);
            psel = 1'b0;
            penable = 1'b0;
        end
    endtask

    task wait_reg_ready;
        begin
            apb_read(12'hDF0, read_value, read_error);
            wait_count = 0;
            while (!read_value[16] && wait_count < 30) begin
                apb_read(12'hDF0, read_value, read_error);
                wait_count = wait_count + 1;
            end
            if (!read_value[16]) begin
                $display("FAIL: debug register transfer timed out");
                failures = failures + 1;
            end
        end
    endtask

    task debug_read_register;
        input [6:0] selector;
        output [31:0] value;
        begin
            apb_write(12'hDF4, {9'b0, 1'b0, 9'b0, selector});
            wait_reg_ready;
            apb_read(12'hDF8, value, read_error);
        end
    endtask

    task debug_write_register;
        input [6:0] selector;
        input [31:0] value;
        begin
            apb_write(12'hDF8, value);
            apb_write(12'hDF4, {9'b0, 1'b1, 9'b0, selector});
            wait_reg_ready;
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        irq = 16'b0;
        event_in = 1'b0;
        psel = 1'b0;
        penable = 1'b0;
        pwrite = 1'b0;
        paddr = 32'b0;
        pwdata = 32'b0;
        pstrb = 4'b0;
        cycle = 0;
        failures = 0;
        repeat (5) @(posedge clk);
        reset_n = 1'b1;
        repeat (200) @(posedge clk);

        apb_write(12'hDF0, 32'hA05F_0003);
        for (wait_count = 0;
             wait_count < 30 && core_halted !== 1'b1;
             wait_count = wait_count + 1)
            @(negedge clk);
        if (core_halted !== 1'b1) begin
            $display("FAIL: control write did not halt core, halt_req=%b pending=%b",
                     halt_request, core.debug_halt_pending_q);
            failures = failures + 1;
            $finish;
        end
        debug_read_register(7'h00, read_value);
        if (read_value < 32'd1) begin
            $display("FAIL: halted R0 did not show progress: %08h",
                     read_value);
            failures = failures + 1;
        end
        halted_r0 = read_value;

        debug_read_register(7'h0F, halted_pc);
        if (halted_pc < 32'h0000_0008) begin
            $display("FAIL: halted PC=%08h", halted_pc);
            failures = failures + 1;
        end

        repeat (20) @(negedge clk);
        debug_read_register(7'h00, read_value);
        if (read_value !== halted_r0) begin
            $display("FAIL: halted core changed R0: %08h -> %08h",
                     halted_r0, read_value);
            failures = failures + 1;
        end

        debug_write_register(7'h00, 32'h1234_5678);
        debug_read_register(7'h00, read_value);
        if (read_value !== 32'h1234_5678) begin
            $display("FAIL: debug R0 write/read expected=12345678 actual=%08h",
                     read_value);
            failures = failures + 1;
        end

        // A single step must retire exactly the incremented loop instruction.
        apb_write(12'hDF0, 32'hA05F_0005);
        for (wait_count = 0;
             wait_count < 30 && core_halted;
             wait_count = wait_count + 1)
            @(negedge clk);
        for (wait_count = 0;
             wait_count < 60 && !core_halted;
             wait_count = wait_count + 1)
            @(negedge clk);
        if (!core_halted || core.regfile.r0_q !== 32'h1234_5679) begin
            $display("FAIL: single step halted=%b R0=%08h",
                     core_halted, core.regfile.r0_q);
            failures = failures + 1;
        end
        debug_read_register(7'h00, read_value);
        if (read_value !== 32'h1234_5679) begin
            $display("FAIL: stepped R0 readback=%08h", read_value);
            failures = failures + 1;
        end

        apb_write(12'hDF0, 32'hA05F_0001);
        repeat (50) @(negedge clk);
        if (core_halted) begin
            $display("FAIL: core did not resume");
            failures = failures + 1;
        end

        if (failures == 0)
            $display("PASS: core halt, register access, step, and resume");
        else
            $display("FAIL: core debug integration (%0d failures)",
                     failures);
        $finish;
    end
endmodule

