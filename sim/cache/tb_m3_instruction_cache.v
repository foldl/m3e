`timescale 1ns/1ps

module tb_m3_instruction_cache;
    reg clk;
    reg reset_n;
    reg cache_enable;
    reg invalidate_all;
    reg invalidate_line_valid;
    reg [31:0] invalidate_line_address;
    reg cpu_req;
    reg [31:0] cpu_addr;
    reg cpu_cacheable;
    wire [31:0] cpu_rdata;
    wire cpu_ready;
    wire cpu_error;
    wire mem_req;
    wire [31:0] mem_addr;
    reg [31:0] mem_rdata;
    reg mem_ready;
    reg mem_error;
    wire [31:0] hit_count;
    wire [31:0] miss_count;

    reg [31:0] memory [0:127];
    reg [2:0] wait_count;
    reg        fill_error_armed;
    integer    fill_success_count;
    integer    fill_error_after;
    reg        hold_response;
    reg        response_held;
    reg [31:0] held_response_data;
    integer failures;
    integer wait_cycles;
    reg [31:0] result;
    reg error_result;

    m3_instruction_cache #(
        .INDEX_BITS(4),
        .LINE_WORDS(4)
    ) dut (
        .clk(clk),
        .reset_n(reset_n),
        .cache_enable(cache_enable),
        .invalidate_all(invalidate_all),
        .invalidate_line_valid(invalidate_line_valid),
        .invalidate_line_address(invalidate_line_address),
        .cpu_req(cpu_req),
        .cpu_addr(cpu_addr),
        .cpu_cacheable(cpu_cacheable),
        .cpu_rdata(cpu_rdata),
        .cpu_ready(cpu_ready),
        .cpu_error(cpu_error),
        .mem_req(mem_req),
        .mem_addr(mem_addr),
        .mem_rdata(mem_rdata),
        .mem_ready(mem_ready),
        .mem_error(mem_error),
        .hit_count(hit_count),
        .miss_count(miss_count)
    );

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if ($test$plusargs("TRACE") && cpu_req && dut.state_q == 2'd0)
            $display("TRACE accept addr=%08h index=%0d word=%0d base=%08h hit=%b",
                     cpu_addr, dut.request_index, dut.request_word,
                     dut.lookup_line_base, dut.request_hit);
    end

    // Two wait states per word. This also checks that the cache holds one
    // memory request stable while a line fill is in progress.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            mem_ready <= 1'b0;
            mem_error <= 1'b0;
            mem_rdata <= 32'b0;
            wait_count <= 3'd0;
            fill_error_armed <= 1'b0;
            fill_success_count <= 0;
            fill_error_after <= 0;
            hold_response <= 1'b0;
            response_held <= 1'b0;
            held_response_data <= 32'b0;
        end else begin
            mem_ready <= 1'b0;
            mem_error <= 1'b0;
            if (!mem_req) begin
                wait_count <= 3'd0;
                response_held <= 1'b0;
            end else if (response_held) begin
                if (!hold_response) begin
                    mem_rdata <= held_response_data;
                    mem_ready <= 1'b1;
                    response_held <= 1'b0;
                    wait_count <= 3'd0;
                end
            end else if (wait_count < 3'd2) begin
                wait_count <= wait_count + 3'd1;
            end else if (fill_error_armed &&
                         (fill_success_count >= fill_error_after)) begin
                mem_error <= 1'b1;
                fill_error_armed <= 1'b0;
                wait_count <= 3'd0;
            end else if (hold_response) begin
                held_response_data <= memory[mem_addr[8:2]];
                response_held <= 1'b1;
                wait_count <= 3'd0;
            end else begin
                mem_rdata <= memory[mem_addr[8:2]];
                if ($test$plusargs("TRACE"))
                    $display("TRACE mem addr=%08h index=%0d data=%08h",
                             mem_addr, mem_addr[8:2],
                             memory[mem_addr[8:2]]);
                mem_ready <= 1'b1;
                if (fill_error_armed)
                    fill_success_count <= fill_success_count + 1;
                wait_count <= 3'd0;
            end
        end
    end

    task cpu_access;
        input [31:0] address;
        input cacheable;
        begin
            @(negedge clk);
            cpu_addr = address;
            cpu_cacheable = cacheable;
            cpu_req = 1'b1;
            wait_cycles = 0;
            while (!cpu_ready && !cpu_error && wait_cycles < 100) begin
                @(negedge clk);
                wait_cycles = wait_cycles + 1;
            end
            result = cpu_rdata;
            error_result = cpu_error;
            if ($test$plusargs("TRACE"))
                $display("TRACE access addr=%08h cacheable=%b data=%08h ready=%b err=%b hit=%0d miss=%0d",
                         address, cacheable, result, cpu_ready, error_result,
                         hit_count, miss_count);
            cpu_req = 1'b0;
            @(negedge clk);
        end
    endtask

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

    task arm_fill_error_after;
        input [31:0] successful_words;
        begin
            fill_error_armed = 1'b1;
            fill_success_count = 0;
            fill_error_after = successful_words;
        end
    endtask

    task check_error;
        input expected;
        input [255:0] label;
        begin
            if (error_result !== expected) begin
                $display("FAIL: %0s expected_error=%b actual=%b",
                         label, expected, error_result);
                failures = failures + 1;
            end
        end
    endtask

    integer index;
    integer misses_before;
    integer hits_before;

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        cache_enable = 1'b1;
        invalidate_all = 1'b0;
        invalidate_line_valid = 1'b0;
        invalidate_line_address = 32'b0;
        cpu_req = 1'b0;
        cpu_addr = 32'b0;
        cpu_cacheable = 1'b1;
        mem_rdata = 32'b0;
        mem_ready = 1'b0;
        mem_error = 1'b0;
        failures = 0;
        for (index = 0; index < 128; index = index + 1)
            memory[index] = 32'h1000_0000 + index;

        repeat (2) @(negedge clk);
        reset_n = 1'b1;

        cpu_access(32'h0000_0000, 1'b1);
        check_word(32'h1000_0000, result, "cold miss word 0");
        if (error_result || miss_count !== 1 || hit_count !== 0) begin
            $display("FAIL: cold miss counts hit=%0d miss=%0d err=%b",
                     hit_count, miss_count, error_result);
            failures = failures + 1;
        end

        cpu_access(32'h0000_0004, 1'b1);
        check_word(32'h1000_0001, result, "same-line hit word 1");
        cpu_access(32'h0000_0008, 1'b1);
        check_word(32'h1000_0002, result, "same-line hit word 2");
        if (hit_count !== 2 || miss_count !== 1) begin
            $display("FAIL: hit counters hit=%0d miss=%0d",
                     hit_count, miss_count);
            failures = failures + 1;
        end

        cpu_access(32'h0000_0040, 1'b1);
        check_word(32'h1000_0010, result, "second line miss");

        @(negedge clk);
        invalidate_line_valid = 1'b1;
        invalidate_line_address = 32'h0000_0000;
        @(negedge clk);
        invalidate_line_valid = 1'b0;
        cpu_access(32'h0000_0000, 1'b1);
        check_word(32'h1000_0000, result, "invalidated line refill");

        cpu_access(32'h0000_0000, 1'b0);
        check_word(32'h1000_0000, result, "non-cacheable bypass");

        cache_enable = 1'b0;
        cpu_access(32'h0000_0000, 1'b1);
        check_word(32'h1000_0000, result, "cache-disabled bypass");
        cache_enable = 1'b1;

        // Leave line B valid in index 0, then fail the replacement fill for
        // line A before it completes. The failed fill must invalidate B at
        // fill start; otherwise B can falsely hit on A's first fetched word.
        cpu_access(32'h0000_0100, 1'b1);
        check_word(32'h1000_0040, result, "mid-fill setup line B");
        arm_fill_error_after(1);
        cpu_access(32'h0000_0000, 1'b1);
        check_error(1'b1, "mid-fill error returned");
        fill_error_armed = 1'b0;
        misses_before = miss_count;
        hits_before = hit_count;
        cpu_access(32'h0000_0100, 1'b1);
        check_word(32'h1000_0040, result,
                   "mid-fill error leaves no false hit");
        if ((miss_count !== misses_before + 1) ||
            (hit_count !== hits_before)) begin
            $display("FAIL: mid-fill error counts hit=%0d/%0d miss=%0d/%0d",
                     hit_count, hits_before, miss_count, misses_before);
            failures = failures + 1;
        end

        // Change memory after the first fill beat and invalidate the line.
        // The in-flight fill must restart from word 0 and publish only the
        // post-invalidation data.
        memory[32] = 32'hDEAD_0020;
        hold_response = 1'b1;
        @(negedge clk);
        cpu_addr = 32'h0000_0080;
        cpu_cacheable = 1'b1;
        cpu_req = 1'b1;
        error_result = 1'b0;
        if ($test$plusargs("TRACE"))
            $display("TRACE waiting for first 0x80 fill beat");
        wait_cycles = 0;
        while (!(response_held && mem_req &&
                 (dut.fill_word_q == 0)) && (wait_cycles < 100)) begin
            @(negedge clk);
            wait_cycles = wait_cycles + 1;
        end
        if (wait_cycles >= 100) begin
            $display("FAIL: timeout waiting for instruction fill beat");
            failures = failures + 1;
        end
        memory[32] = 32'hCAFE_0020;
        invalidate_line_valid = 1'b1;
        invalidate_line_address = 32'h0000_0080;
        @(negedge clk);
        invalidate_line_valid = 1'b0;
        if (!mem_req) begin
            $display("FAIL: invalidated fill dropped its outstanding request");
            failures = failures + 1;
        end
        hold_response = 1'b0;
        wait_cycles = 0;
        while (!cpu_ready && !cpu_error && wait_cycles < 100) begin
            @(negedge clk);
            wait_cycles = wait_cycles + 1;
        end
        result = cpu_rdata;
        error_result = cpu_error;
        cpu_req = 1'b0;
        @(negedge clk);
        check_word(32'hCAFE_0020, result,
                   "invalidate refills word 0");
        check_error(1'b0, "invalidate fill completed");
        cpu_access(32'h0000_0080, 1'b1);
        check_word(32'hCAFE_0020, result,
                   "invalidate fill leaves fresh hit");

        if (failures == 0)
            $display("PASS: m3_instruction_cache");
        else
            $display("FAIL: m3_instruction_cache (%0d failures)",
                     failures);
        $finish;
    end
endmodule

