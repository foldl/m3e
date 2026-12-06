`timescale 1ns/1ps

module tb_m3_fetch_unit;
    reg         clk;
    reg         reset_n;
    wire        instr_req;
    wire [31:0] instr_addr;
    reg  [31:0] instr_rdata;
    reg         instr_ready;
    reg         instr_error;
    reg         redirect_valid;
    reg  [31:0] redirect_addr;
    reg         instruction_accept;
    wire        instruction_valid;
    wire [31:0] instruction_pc;
    wire [15:0] instruction_hw1;
    wire [15:0] instruction_hw2;
    wire        instruction_is_32bit;
    wire        fetch_error;

    integer failures;
    integer requests;

    m3_fetch_unit dut (
        .clk(clk),
        .reset_n(reset_n),
        .instr_req(instr_req),
        .instr_addr(instr_addr),
        .instr_rdata(instr_rdata),
        .instr_ready(instr_ready),
        .instr_error(instr_error),
        .redirect_valid(redirect_valid),
        .redirect_addr(redirect_addr),
        .instruction_accept(instruction_accept),
        .instruction_valid(instruction_valid),
        .instruction_pc(instruction_pc),
        .instruction_hw1(instruction_hw1),
        .instruction_hw2(instruction_hw2),
        .instruction_is_32bit(instruction_is_32bit),
        .fetch_error(fetch_error)
    );

    always #5 clk = ~clk;

    // Two wait states before returning an aligned instruction word.
    reg [1:0] wait_count;
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            instr_ready <= 1'b0;
            instr_error <= 1'b0;
            wait_count <= 2'd0;
        end else if (!instr_req) begin
            instr_ready <= 1'b0;
            instr_error <= 1'b0;
            wait_count <= 2'd0;
        end else if (!instr_ready) begin
            if (wait_count == 2'd2) begin
                wait_count <= 2'd0;
                instr_ready <= 1'b1;
                if (instr_addr[31:2] == 30'd0) begin
                    // 0x2001: movs r0,#1
                    // 0xBF00: nop
                    // 0xF000,0xF801: starts a valid-length 32-bit instruction
                    instr_rdata <= 32'hBF00_2001;
                end else if (instr_addr[31:2] == 30'd1) begin
                    instr_rdata <= 32'hF801_F000;
                end else begin
                    instr_rdata <= 32'hBF00_BF00;
                end
            end else begin
                wait_count <= wait_count + 2'd1;
            end
        end else begin
            instr_ready <= 1'b0;
            wait_count <= 2'd0;
        end
    end

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        instr_rdata = 32'b0;
        instr_ready = 1'b0;
        instr_error = 1'b0;
        redirect_valid = 1'b0;
        redirect_addr = 32'b0;
        instruction_accept = 1'b0;
        failures = 0;
        requests = 0;

        repeat (2) @(negedge clk);
        reset_n = 1'b1;
        @(negedge clk);
        redirect_valid = 1'b1;
        redirect_addr = 32'h0000_0000;
        @(negedge clk);
        redirect_valid = 1'b0;

        wait (instruction_valid === 1'b1);
        if (instruction_hw1 !== 16'h2001 || instruction_pc !== 32'h0 ||
            instruction_is_32bit !== 1'b0) begin
            $display("FAIL: first instruction hw1=%04h pc=%08h is32=%b",
                     instruction_hw1, instruction_pc, instruction_is_32bit);
            failures = failures + 1;
        end

        @(negedge clk);
        instruction_accept = 1'b1;
        @(negedge clk);
        instruction_accept = 1'b0;

        wait (instruction_valid === 1'b1);
        if (instruction_hw1 !== 16'hBF00 || instruction_pc !== 32'h2) begin
            $display("FAIL: second instruction hw1=%04h pc=%08h",
                     instruction_hw1, instruction_pc);
            failures = failures + 1;
        end

        @(negedge clk);
        instruction_accept = 1'b1;
        @(negedge clk);
        instruction_accept = 1'b0;

        wait (instruction_valid === 1'b1);
        if (instruction_hw1 !== 16'hF000 || instruction_hw2 !== 16'hF801 ||
            instruction_pc !== 32'h4 || instruction_is_32bit !== 1'b1) begin
            $display("FAIL: 32-bit instruction hw1=%04h hw2=%04h pc=%08h is32=%b",
                     instruction_hw1, instruction_hw2,
                     instruction_pc, instruction_is_32bit);
            failures = failures + 1;
        end

        @(negedge clk);
        instruction_accept = 1'b1;
        @(negedge clk);
        instruction_accept = 1'b0;

        wait (instruction_valid === 1'b1);
        if (instruction_pc !== 32'h8 || instruction_hw1 !== 16'hBF00) begin
            $display("FAIL: post-32-bit fetch pc=%08h hw1=%04h",
                     instruction_pc, instruction_hw1);
            failures = failures + 1;
        end

        @(negedge clk);
        redirect_valid = 1'b1;
        redirect_addr = 32'h20;
        @(negedge clk);
        redirect_valid = 1'b0;
        if (instruction_valid !== 1'b0) begin
            $display("FAIL: redirect did not flush instruction");
            failures = failures + 1;
        end

        if (failures == 0)
            $display("PASS: m3_fetch_unit");
        else
            $display("FAIL: m3_fetch_unit (%0d failures)", failures);
        $finish;
    end
endmodule

