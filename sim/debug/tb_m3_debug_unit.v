`timescale 1ns/1ps

module tb_m3_debug_unit;
    reg         clk;
    reg         reset_n;
    reg  [31:0] paddr;
    reg  [31:0] pwdata;
    reg         psel;
    reg         penable;
    reg         pwrite;
    reg  [3:0]  pstrb;
    wire        pready;
    wire [31:0] prdata;
    wire        pslverr;

    reg         core_halted;
    reg         core_lockup;
    reg         core_sleep;
    reg         core_retire;
    reg         core_reg_ready;
    reg  [31:0] core_reg_data;
    wire        halt_request;
    wire        resume_request;
    wire        step_request;
    wire        reg_access_valid;
    wire        reg_access_write;
    wire [6:0]  reg_selector;
    wire [31:0] reg_write_data;

    integer failures;

    m3_debug_unit dut (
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
        .core_lockup(core_lockup),
        .core_sleep(core_sleep),
        .core_retire(core_retire),
        .core_reg_ready(core_reg_ready),
        .core_reg_data(core_reg_data),
        .debug_event_valid(1'b0),
        .halt_request(halt_request),
        .resume_request(resume_request),
        .step_request(step_request),
        .reg_access_valid(reg_access_valid),
        .reg_access_write(reg_access_write),
        .reg_selector(reg_selector),
        .reg_write_data(reg_write_data)
    );

    always #5 clk = ~clk;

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

    reg [31:0] read_value;
    reg        read_error;

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        paddr = 32'b0;
        pwdata = 32'b0;
        psel = 1'b0;
        penable = 1'b0;
        pwrite = 1'b0;
        pstrb = 4'b0;
        core_halted = 1'b0;
        core_lockup = 1'b0;
        core_sleep = 1'b0;
        core_retire = 1'b0;
        core_reg_ready = 1'b0;
        core_reg_data = 32'b0;
        failures = 0;

        repeat (3) @(negedge clk);
        reset_n = 1'b1;
        repeat (2) @(negedge clk);

        // Wrong DBGKEY must not alter control state.
        apb_write(12'hDF0, 32'h0000_0003);
        if (halt_request) begin
            $display("FAIL: bad DHCSR key generated halt");
            failures = failures + 1;
        end

        apb_write(12'hDF0, 32'hA05F_0003);
        if (!halt_request) begin
            $display("FAIL: valid C_DEBUGEN+C_HALT did not halt");
            failures = failures + 1;
        end
        core_halted = 1'b1;

        // DCRDR write followed by a DCRSR write command.
        apb_write(12'hDF8, 32'hDEAD_BEEF);
        apb_write(12'hDF4, 32'h0001_0000);
        if (!reg_access_valid || !reg_access_write ||
            reg_selector != 7'd0 || reg_write_data != 32'hDEAD_BEEF) begin
            $display("FAIL: reg write valid=%b write=%b sel=%0d data=%08h",
                     reg_access_valid, reg_access_write,
                     reg_selector, reg_write_data);
            failures = failures + 1;
        end
        @(negedge clk);
        core_reg_ready = 1'b1;
        @(negedge clk);
        core_reg_ready = 1'b0;
        apb_read(12'hDF0, read_value, read_error);
        if (read_error || !read_value[16]) begin
            $display("FAIL: S_REGRDY did not set, DHCSR=%08h err=%b",
                     read_value, read_error);
            failures = failures + 1;
        end

        // DCRSR read command moves core data into DCRDR.
        core_reg_data = 32'h1234_5678;
        apb_write(12'hDF4, 32'h0000_0001);
        if (reg_access_write || reg_selector != 7'd1) begin
            $display("FAIL: reg read selector or direction wrong");
            failures = failures + 1;
        end
        @(negedge clk);
        core_reg_ready = 1'b1;
        @(negedge clk);
        core_reg_ready = 1'b0;
        apb_read(12'hDF8, read_value, read_error);
        if (read_error || read_value != 32'h1234_5678) begin
            $display("FAIL: DCRDR read value=%08h err=%b",
                     read_value, read_error);
            failures = failures + 1;
        end

        // C_STEP while halted releases one instruction.
        apb_write(12'hDF0, 32'hA05F_0005);
        if (!step_request) begin
            $display("FAIL: step request missing");
            failures = failures + 1;
        end
        core_halted = 1'b0;

        // DEMCR byte writes and readback.
        apb_write(12'hDFC, 32'h0100_0401);
        apb_read(12'hDFC, read_value, read_error);
        if (read_error || read_value != 32'h0100_0401) begin
            $display("FAIL: DEMCR readback value=%08h err=%b",
                     read_value, read_error);
            failures = failures + 1;
        end

        // Register access while running must signal PSLVERR.
        apb_read(12'hDF8, read_value, read_error);
        if (!read_error) begin
            $display("FAIL: DCRDR access while running did not error");
            failures = failures + 1;
        end

        if (failures == 0)
            $display("PASS: m3_debug_unit");
        else
            $display("FAIL: m3_debug_unit (%0d failures)", failures);
        $finish;
    end
endmodule

