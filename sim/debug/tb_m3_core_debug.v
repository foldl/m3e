`timescale 1ns/1ps

// Core-level M3E-3 debug integration.
//
// Programs below are assembled by hand because the repository does not
// require an ARM assembler. The test drives CoreDebug over the direct APB
// port and drives FPB/DWT registers through CPU PPB load/store instructions.
module tb_m3_core_debug;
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
    wire        instr_cacheable;
    wire        data_cacheable;
    wire        data_bufferable;
    wire        data_shareable;
    wire        icache_enable;
    wire        dcache_enable;

    wire        debug_event_valid;
    wire [2:0]  debug_event_kind;
    wire [31:0] debug_event_pc;
    wire [31:0] debug_event_address;
    wire [31:0] debug_event_data;
    wire        trace_valid;
    wire [2:0]  trace_kind;
    wire [31:0] trace_pc;
    wire [31:0] trace_address;
    wire [31:0] trace_data;
    wire [8:0]  trace_exception;
    reg         trace_ready;

    reg         psel;
    reg         penable;
    reg         pwrite;
    reg  [31:0] paddr;
    reg  [31:0] pwdata;
    reg  [3:0]  pstrb;
    wire        pready;
    wire [31:0] prdata;
    wire        pslverr;

    wire        halt_request;
    wire        resume_request;
    wire        step_request;
    wire        reg_access_valid;
    wire        reg_access_write;
    wire [6:0]  reg_selector;
    wire [31:0] reg_write_data;

    wire        debug_enable;
    wire        trace_enable;
    wire        monitor_enable;
    wire        monitor_pending;
    wire        monitor_step;
    wire        monitor_request;
    wire [10:0] vector_catch;

    integer failures;
    integer wait_index;
    integer trace_retire_count;
    integer trace_exception_count;
    integer trace_dwt_count;
    integer trace_watch_count;
    integer trace_fpb_count;
    integer trace_total_count;
    reg [8:0] trace_last_exception;
    reg [2:0] last_debug_kind;
    reg [31:0] last_debug_pc;
    reg [31:0] last_debug_address;
    reg [31:0] last_debug_data;
    reg remap_fetch_seen;
    reg remap_mpu_original_seen;
    reg [31:0] read_value;
    reg        read_error;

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
        .sleep(sleep),
        .lockup(lockup),
        .fault(fault),
        .core_halted(core_halted),
        .core_retired(core_retired),
        .core_reg_ready(core_reg_ready),
        .core_reg_read_data(core_reg_read_data),
        .debug_event_valid(debug_event_valid),
        .debug_event_kind(debug_event_kind),
        .debug_event_pc(debug_event_pc),
        .debug_event_address(debug_event_address),
        .debug_event_data(debug_event_data),
        .trace_valid(trace_valid),
        .trace_ready(trace_ready),
        .trace_kind(trace_kind),
        .trace_pc(trace_pc),
        .trace_address(trace_address),
        .trace_data(trace_data),
        .trace_exception(trace_exception),
        .instr_cacheable(instr_cacheable),
        .data_cacheable(data_cacheable),
        .data_bufferable(data_bufferable),
        .data_shareable(data_shareable),
        .icache_enable(icache_enable),
        .dcache_enable(dcache_enable)
    );

    m3_debug_unit debug_unit (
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
        .monitor_enable(monitor_enable),
        .monitor_pending(monitor_pending),
        .monitor_step(monitor_step),
        .monitor_request(monitor_request),
        .vector_catch(vector_catch)
    );

    m3_memory_model #(
        .MEM_BYTES(32'd65536),
        .INSTR_WAIT_CYCLES(32'd0),
        .DATA_WAIT_CYCLES(32'd1),
        .INIT_FILE("")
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

    always @(posedge clk) begin
        if (!reset_n) begin
            trace_retire_count    <= 0;
            trace_exception_count <= 0;
            trace_dwt_count       <= 0;
            trace_watch_count     <= 0;
            trace_fpb_count       <= 0;
            trace_total_count     <= 0;
            trace_last_exception  <= 9'b0;
        end else begin
            if (debug_event_valid) begin
                last_debug_kind    <= debug_event_kind;
                last_debug_pc      <= debug_event_pc;
                last_debug_address <= debug_event_address;
                last_debug_data    <= debug_event_data;
            end

            if (trace_valid && trace_ready) begin
                trace_total_count <= trace_total_count + 1;
                case (trace_kind)
                    3'd1: trace_retire_count <= trace_retire_count + 1;
                    3'd2, 3'd3: begin
                        trace_exception_count <= trace_exception_count + 1;
                        trace_last_exception <= trace_exception;
                    end
                    3'd4: trace_watch_count <= trace_watch_count + 1;
                    3'd5: trace_fpb_count <= trace_fpb_count + 1;
                    3'd6: trace_dwt_count <= trace_dwt_count + 1;
                    default: begin end
                endcase
            end
        end
    end

    always @(posedge clk) begin
        if (reset_n && instr_req &&
            (core.fetch_instr_addr == 32'h0000_0100) &&
            (instr_addr == 32'h2000_2004))
            remap_fetch_seen <= 1'b1;
        if (reset_n && instr_req &&
            (core.fetch_instr_addr == 32'h0000_0100) &&
            (instr_addr == 32'h2000_2004) &&
            (core.g_mpu.memory_protection_unit.instruction_address ==
             32'h0000_0100))
            remap_mpu_original_seen <= 1'b1;
    end

    task check_equal;
        input [255:0] label;
        input [31:0] expected;
        input [31:0] actual;
        begin
            if (actual !== expected) begin
                $display("FAIL: %0s expected=%08h actual=%08h",
                         label, expected, actual);
                failures = failures + 1;
            end
        end
    endtask

    task apb_write;
        input [11:0] address;
        input [31:0] value;
        begin
            @(negedge clk);
            psel = 1'b1;
            penable = 1'b0;
            pwrite = 1'b1;
            paddr = {20'b0, address};
            pwdata = value;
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
        output [31:0] value;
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
            value = prdata;
            error = pslverr;
            @(negedge clk);
            psel = 1'b0;
            penable = 1'b0;
        end
    endtask

    task reset_core_and_debug;
        begin
            reset_n = 1'b0;
            psel = 1'b0;
            penable = 1'b0;
            pwrite = 1'b0;
            paddr = 32'b0;
            pwdata = 32'b0;
            pstrb = 4'b0;
            repeat (6) @(posedge clk);
            #1 reset_n = 1'b1;
            repeat (2) @(negedge clk);
        end
    endtask

    task wait_cycles;
        input integer count;
        integer index;
        begin
            for (index = 0; index < count; index = index + 1)
                @(negedge clk);
        end
    endtask

    task wait_for_halt;
        input integer maximum;
        output success;
        integer index;
        begin
            success = 1'b0;
            for (index = 0; index < maximum; index = index + 1) begin
                if (core_halted) begin
                    success = 1'b1;
                    index = maximum;
                end else begin
                    @(negedge clk);
                end
            end
            if (!success)
                $display("FAIL: timed out waiting for core halt");
        end
    endtask

    task clear_memory;
        integer index;
        begin
            for (index = 0; index < 65536; index = index + 1)
                memory.memory[index] = 8'h00;
        end
    endtask

    task write_halfword;
        input [31:0] address;
        input [15:0] value;
        integer index;
        begin
            index = address & 32'h0000_FFFF;
            memory.memory[index] = value[7:0];
            memory.memory[index + 1] = value[15:8];
        end
    endtask

    task write_word;
        input [31:0] address;
        input [31:0] value;
        begin
            write_halfword(address, value[15:0]);
            write_halfword(address + 32'd2, value[31:16]);
        end
    endtask

    task load_vectors;
        begin
            write_word(32'h0000_0000, 32'h2000_1000);
            write_word(32'h0000_0004, 32'h0000_0009);
        end
    endtask

    task load_fpb_program;
        begin
            clear_memory();
            load_vectors();
            // r1 = 0xE0002000, enable FPB, read FP_CTRL, program
            // a comparator for 0x26, then reach 0x26 after two NOPs.
            write_halfword(32'h08, 16'hF242); // movw r1,#0x2000
            write_halfword(32'h0A, 16'h0100);
            write_halfword(32'h0C, 16'hF2CE); // movt r1,#0xE000
            write_halfword(32'h0E, 16'h0100);
            write_halfword(32'h10, 16'h2003); // movs r0,#3
            write_halfword(32'h12, 16'hF8C1); // str.w r0,[r1,#0]
            write_halfword(32'h14, 16'h0000);
            write_halfword(32'h16, 16'hF8D1); // ldr.w r2,[r1,#0]
            write_halfword(32'h18, 16'h2000);
            write_halfword(32'h1A, 16'hF240); // movw r0,#0x0027
            write_halfword(32'h1C, 16'h0027);
            write_halfword(32'h1E, 16'hF8C1); // str.w r0,[r1,#8]
            write_halfword(32'h20, 16'h0008);
            write_halfword(32'h22, 16'hBF00);
            write_halfword(32'h24, 16'hBF00);
            write_halfword(32'h26, 16'h2222); // breakpoint target
            write_halfword(32'h28, 16'h2001);
            write_halfword(32'h2A, 16'hE7FE);
        end
    endtask

    task load_remap_program;
        begin
            clear_memory();
            load_vectors();
            write_halfword(32'h08, 16'hF242); // movw r1,#0x2000
            write_halfword(32'h0A, 16'h0100);
            write_halfword(32'h0C, 16'hF2CE); // movt r1,#0xE000
            write_halfword(32'h0E, 16'h0100);
            write_halfword(32'h10, 16'h2003); // movs r0,#3
            write_halfword(32'h12, 16'hF8C1); // str.w r0,[r1,#0]
            write_halfword(32'h14, 16'h0000);
            write_halfword(32'h16, 16'hF242); // movw r0,#0x2000
            write_halfword(32'h18, 16'h0000);
            write_halfword(32'h1A, 16'hF2C2); // movt r0,#0x2000
            write_halfword(32'h1C, 16'h0000);
            write_halfword(32'h1E, 16'hF8C1); // str.w r0,[r1,#4]
            write_halfword(32'h20, 16'h0004);
            write_halfword(32'h22, 16'hF240); // movw r0,#0x0100
            write_halfword(32'h24, 16'h1000);
            write_halfword(32'h26, 16'hF2C8); // movt r0,#0x8000
            write_halfword(32'h28, 16'h0000);
            write_halfword(32'h2A, 16'hF8C1); // str.w r0,[r1,#0xC]
            write_halfword(32'h2C, 16'h000C);
            write_halfword(32'h2E, 16'hBF00);
            write_halfword(32'h30, 16'hBF00);
            write_halfword(32'h32, 16'hE065); // b 0x100
            write_halfword(32'h100, 16'h2001); // replaced MOVS r2,#1
            write_halfword(32'h102, 16'hE7FE);
            write_halfword(32'h104, 16'hE7FE);
            // Remapped comparator-one word: ADR r2, original PC+4; NOP.
            write_halfword(32'h2004, 16'hA200);
            write_halfword(32'h2006, 16'hBF00);
        end
    endtask

    task load_dwt_program;
        input [31:0] function_value;
        input read_access;
        begin
            clear_memory();
            load_vectors();
            write_halfword(32'h08, 16'hF241); // movw r1,#0x1000
            write_halfword(32'h0A, 16'h0100);
            write_halfword(32'h0C, 16'hF2CE); // movt r1,#0xE000
            write_halfword(32'h0E, 16'h0100);
            write_halfword(32'h10, 16'hF240); // movw r0,#0
            write_halfword(32'h12, 16'h0000);
            write_halfword(32'h14, 16'hF2C2); // movt r0,#0x2000
            write_halfword(32'h16, 16'h0000);
            write_halfword(32'h18, 16'hF8C1); // str.w r0,[r1,#0x20]
            write_halfword(32'h1A, 16'h0020);
            write_halfword(32'h1C, 16'h2200 |
                               function_value[7:0]);
            write_halfword(32'h1E, 16'hF8C1); // str.w r2,[r1,#0x28]
            write_halfword(32'h20, 16'h2028);
            write_halfword(32'h22, 16'hF8D1); // ldr.w r4,[r1,#0]
            write_halfword(32'h24, 16'h4000);
            write_halfword(32'h26, 16'h2200);
            write_halfword(32'h28, 16'hBF00);
            if (read_access) begin
                write_halfword(32'h2A, 16'hF8D0); // ldr.w r3,[r0,#0]
            end else begin
                write_halfword(32'h2A, 16'hF8C0); // str.w r3,[r0,#0]
            end
            write_halfword(32'h2C, 16'h3000);
            write_halfword(32'h2E, 16'h2255);
            write_halfword(32'h30, 16'hE7FE);
        end
    endtask

    task load_trace_program;
        begin
            clear_memory();
            load_vectors();
            // Configure DWT data-address trace at 0xE0001000.
            write_halfword(32'h08, 16'hF241); // movw r1,#0x1000
            write_halfword(32'h0A, 16'h0100);
            write_halfword(32'h0C, 16'hF2CE); // movt r1,#0xE000
            write_halfword(32'h0E, 16'h0100);
            write_halfword(32'h10, 16'hF240); // movw r0,#0
            write_halfword(32'h12, 16'h0000);
            write_halfword(32'h14, 16'hF2C2); // movt r0,#0x2000
            write_halfword(32'h16, 16'h0000);
            write_halfword(32'h18, 16'hF8C1); // str.w r0,[r1,#0x20]
            write_halfword(32'h1A, 16'h0020);
            write_halfword(32'h1C, 16'h2202); // function 2: data trace
            write_halfword(32'h1E, 16'hF8C1); // str.w r2,[r1,#0x28]
            write_halfword(32'h20, 16'h2028);
            write_halfword(32'h22, 16'h2200);
            write_halfword(32'h24, 16'hF8D0); // ldr.w r3,[r0,#0]
            write_halfword(32'h26, 16'h3000);
            write_halfword(32'h28, 16'hE004); // b 0x34, over vector slot
            write_halfword(32'h2A, 16'hBF00);
            // SVC vector at 0x2C points to the Thumb handler at 0x50.
            write_word(32'h0000_002C, 32'h0000_0051);
            write_halfword(32'h30, 16'hBF00);
            write_halfword(32'h32, 16'hBF00);
            write_halfword(32'h34, 16'hDF00); // svc #0
            write_halfword(32'h50, 16'h2266);
            write_halfword(32'h52, 16'hE7FE);
        end
    endtask

    task load_hardfault_catch_program;
        begin
            clear_memory();
            load_vectors();
            write_halfword(32'h08, 16'h2028); // delay for APB setup
            write_halfword(32'h0A, 16'h3801);
            write_halfword(32'h0C, 16'hD1FD);
            write_halfword(32'h0E, 16'hBE00); // bkpt #0
            write_halfword(32'h10, 16'hE7FE);
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        irq = 16'b0;
        event_in = 1'b0;
        trace_ready = 1'b0;
        psel = 1'b0;
        penable = 1'b0;
        pwrite = 1'b0;
        paddr = 32'b0;
        pwdata = 32'b0;
        pstrb = 4'b0;
        failures = 0;
        trace_retire_count = 0;
        trace_exception_count = 0;
        trace_dwt_count = 0;
        trace_watch_count = 0;
        trace_fpb_count = 0;
        trace_total_count = 0;
        trace_last_exception = 9'b0;
        last_debug_kind = 3'b0;
        last_debug_pc = 32'b0;
        last_debug_address = 32'b0;
        last_debug_data = 32'b0;
        remap_fetch_seen = 1'b0;
        remap_mpu_original_seen = 1'b0;

        #1;

        // FPB breakpoint halts before the matched instruction executes.
        load_fpb_program();
        remap_fetch_seen = 1'b0;
        remap_mpu_original_seen = 1'b0;
        reset_core_and_debug();
        apb_write(12'hDF0, 32'hA05F_0001);
        wait_for_halt(400, read_error);
        if (!read_error) failures = failures + 1;
        check_equal("FPB halt PC", 32'h0000_0026,
                    core.architectural_pc_q);
        check_equal("FPB PPB readback", 32'h1000_0041,
                    core.regfile.r2_q);
        check_equal("FPB event kind", 32'h0000_0001,
                    last_debug_kind);
        check_equal("FPB event PC", 32'h0000_0026,
                    last_debug_pc);

        // Without C_DEBUGEN the same breakpoint must not halt execution.
        load_fpb_program();
        reset_core_and_debug();
        wait_cycles(180);
        check_equal("disabled FPB still halted", 32'h0000_0000,
                    core_halted);
        check_equal("disabled FPB target ran", 32'h0000_0022,
                    core.regfile.r2_q);

        // FPB remap changes the fetch address while ADR remains PC-relative
        // to the original 0x100 instruction address.
        load_remap_program();
        remap_fetch_seen = 1'b0;
        remap_mpu_original_seen = 1'b0;
        trace_ready = 1'b0;
        reset_core_and_debug();
        wait_cycles(500);
        check_equal("remapped external fetch", 32'h0000_0001,
                    remap_fetch_seen);
        check_equal("MPU used original fetch address", 32'h0000_0001,
                    remap_mpu_original_seen);
        check_equal("PC-relative original address", 32'h0000_0104,
                    core.regfile.r2_q);
        check_equal("remap did not halt", 32'h0000_0000,
                    core_halted);

        // DWT read watchpoint: transaction completes, then debug halts at the
        // next instruction boundary.
        load_dwt_program(32'd5, 1'b1);
        last_debug_kind = 3'b0;
        reset_core_and_debug();
        apb_write(12'hDF0, 32'hA05F_0001);
        wait_for_halt(400, read_error);
        if (!read_error) failures = failures + 1;
        check_equal("DWT read watch PC", 32'h0000_002E,
                    core.architectural_pc_q);
        check_equal("DWT read watch marker", 32'h0000_0000,
                    core.regfile.r2_q);
        check_equal("DWT PPB control read", 32'h0000_0003,
                    core.regfile.r4_q[31:28]);
        check_equal("DWT read event kind", 32'h0000_0002,
                    last_debug_kind);
        check_equal("DWT read event address", 32'h2000_0000,
                    last_debug_address);

        // DWT write watchpoint uses the same event/halt path.
        load_dwt_program(32'd6, 1'b0);
        last_debug_kind = 3'b0;
        reset_core_and_debug();
        apb_write(12'hDF0, 32'hA05F_0001);
        wait_for_halt(400, read_error);
        if (!read_error) failures = failures + 1;
        check_equal("DWT write watch PC", 32'h0000_002E,
                    core.architectural_pc_q);
        check_equal("DWT write watch marker", 32'h0000_0000,
                    core.regfile.r2_q);
        check_equal("DWT write event kind", 32'h0000_0002,
                    last_debug_kind);
        check_equal("DWT write event address", 32'h2000_0000,
                    last_debug_address);

        // With halting debug disabled, DWT instrumentation is passive.
        load_dwt_program(32'd6, 1'b0);
        reset_core_and_debug();
        wait_cycles(220);
        check_equal("disabled DWT still halted", 32'h0000_0000,
                    core_halted);
        check_equal("disabled DWT marker ran", 32'h0000_0055,
                    core.regfile.r2_q);

        // TRCENA enables retire, exception-entry, and DWT trace packets.
        load_trace_program();
        reset_core_and_debug();
        trace_retire_count = 0;
        trace_exception_count = 0;
        trace_dwt_count = 0;
        trace_total_count = 0;
        trace_last_exception = 9'b0;
        trace_ready = 1'b1;
        apb_write(12'hDFC, 32'h0100_0000);
        wait_cycles(900);
        trace_ready = 1'b0;
        if (trace_retire_count == 0) begin
            $display("FAIL: no instruction-retire trace packets");
            failures = failures + 1;
        end
        if (trace_exception_count == 0 ||
            trace_last_exception != 9'd11) begin
            $display("FAIL: missing SVC exception trace, count=%0d number=%0d",
                     trace_exception_count, trace_last_exception);
            failures = failures + 1;
        end
        if (trace_dwt_count == 0) begin
            $display("FAIL: no DWT trace packets");
            failures = failures + 1;
        end
        check_equal("trace handler ran", 32'h0000_0066,
                    core.regfile.r2_q);

        // Disabled TRCENA must suppress all packets.
        load_trace_program();
        reset_core_and_debug();
        trace_retire_count = 0;
        trace_exception_count = 0;
        trace_dwt_count = 0;
        trace_total_count = 0;
        trace_ready = 1'b1;
        wait_cycles(900);
        trace_ready = 1'b0;
        check_equal("disabled trace packet count", 32'h0000_0000,
                    trace_total_count);
        check_equal("disabled trace handler ran", 32'h0000_0066,
                    core.regfile.r2_q);

        // DEMCR VC_HARDERR catches HardFault before exception entry.
        load_hardfault_catch_program();
        last_debug_kind = 3'b0;
        reset_core_and_debug();
        apb_write(12'hDFC, 32'h0000_0400);
        apb_write(12'hDF0, 32'hA05F_0001);
        wait_for_halt(500, read_error);
        if (!read_error) failures = failures + 1;
        check_equal("HardFault vector-catch kind", 32'h0000_0003,
                    last_debug_kind);
        check_equal("HardFault vector-catch state", 32'h0000_0000,
                    core.exception_number_q);
        check_equal("HardFault vector-catch pending", 32'h0000_0001,
                    core.scs_hardfault_pending);

        if (failures == 0)
            $display("PASS: core FPB/DWT/trace/debug integration");
        else
            $display("FAIL: core debug integration (%0d failures)",
                     failures);
        $finish;
    end
endmodule
