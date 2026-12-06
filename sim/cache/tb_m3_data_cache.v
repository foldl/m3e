`timescale 1ns/1ps

module tb_m3_data_cache;
    reg clk;
    reg reset_n;
    reg cache_enable;
    reg invalidate_all;
    reg cpu_req;
    reg [31:0] cpu_addr;
    reg cpu_we;
    reg [31:0] cpu_wdata;
    reg [3:0] cpu_wstrb;
    reg cpu_cacheable;
    wire [31:0] cpu_rdata;
    wire cpu_ready;
    wire cpu_error;
    wire mem_req;
    wire [31:0] mem_addr;
    wire mem_we;
    wire [31:0] mem_wdata;
    wire [3:0] mem_wstrb;
    reg [31:0] mem_rdata;
    reg mem_ready;
    reg mem_error;
    wire [31:0] hit_count;
    wire [31:0] miss_count;

    reg [31:0] memory [0:127];
    reg [2:0] wait_count;
    reg        write_ready_error_armed;
    reg        fill_error_armed;
    integer    fill_success_count;
    integer    fill_error_after;
    integer failures;
    integer wait_cycles;
    reg [31:0] result;
    reg [31:0] expected_word;
    reg error_result;
    integer index;

    m3_data_cache #(
        .INDEX_BITS(4),
        .LINE_WORDS(4)
    ) dut (
        .clk(clk),
        .reset_n(reset_n),
        .cache_enable(cache_enable),
        .invalidate_all(invalidate_all),
        .cpu_req(cpu_req),
        .cpu_addr(cpu_addr),
        .cpu_we(cpu_we),
        .cpu_wdata(cpu_wdata),
        .cpu_wstrb(cpu_wstrb),
        .cpu_cacheable(cpu_cacheable),
        .cpu_rdata(cpu_rdata),
        .cpu_ready(cpu_ready),
        .cpu_error(cpu_error),
        .mem_req(mem_req),
        .mem_addr(mem_addr),
        .mem_we(mem_we),
        .mem_wdata(mem_wdata),
        .mem_wstrb(mem_wstrb),
        .mem_rdata(mem_rdata),
        .mem_ready(mem_ready),
        .mem_error(mem_error),
        .hit_count(hit_count),
        .miss_count(miss_count)
    );

    always #5 clk = ~clk;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            mem_ready <= 1'b0;
            mem_error <= 1'b0;
            mem_rdata <= 32'b0;
            wait_count <= 3'd0;
            write_ready_error_armed <= 1'b0;
            fill_error_armed <= 1'b0;
            fill_success_count <= 0;
            fill_error_after <= 0;
        end else begin
            mem_ready <= 1'b0;
            mem_error <= 1'b0;
            if (!mem_req) begin
                wait_count <= 3'd0;
            end else if (wait_count < 3'd1) begin
                wait_count <= wait_count + 3'd1;
            end else if (write_ready_error_armed) begin
                mem_ready <= 1'b1;
                mem_error <= 1'b1;
                write_ready_error_armed <= 1'b0;
                wait_count <= 3'd0;
            end else if (fill_error_armed &&
                         (fill_success_count >= fill_error_after)) begin
                mem_error <= 1'b1;
                fill_error_armed <= 1'b0;
                wait_count <= 3'd0;
            end else begin
                mem_rdata <= memory[mem_addr[8:2]];
                if (mem_we) begin
                    if (mem_wstrb[0])
                        memory[mem_addr[8:2]][7:0] <= mem_wdata[7:0];
                    if (mem_wstrb[1])
                        memory[mem_addr[8:2]][15:8] <= mem_wdata[15:8];
                    if (mem_wstrb[2])
                        memory[mem_addr[8:2]][23:16] <= mem_wdata[23:16];
                    if (mem_wstrb[3])
                        memory[mem_addr[8:2]][31:24] <= mem_wdata[31:24];
                end
                mem_ready <= 1'b1;
                if (fill_error_armed)
                    fill_success_count <= fill_success_count + 1;
                wait_count <= 3'd0;
            end
        end
    end

    task cpu_access;
        input [31:0] address;
        input we;
        input [31:0] write_data;
        input [3:0] write_strobes;
        input cacheable;
        begin
            @(negedge clk);
            cpu_addr = address;
            cpu_we = we;
            cpu_wdata = write_data;
            cpu_wstrb = write_strobes;
            cpu_cacheable = cacheable;
            cpu_req = 1'b1;
            wait_cycles = 0;
            while (!cpu_ready && !cpu_error && wait_cycles < 100) begin
                @(negedge clk);
                wait_cycles = wait_cycles + 1;
            end
            result = cpu_rdata;
            error_result = cpu_error;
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

    task arm_write_ready_error;
        begin
            write_ready_error_armed = 1'b1;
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

    integer misses_before;
    integer hits_before;

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        cache_enable = 1'b1;
        invalidate_all = 1'b0;
        cpu_req = 1'b0;
        cpu_addr = 32'b0;
        cpu_we = 1'b0;
        cpu_wdata = 32'b0;
        cpu_wstrb = 4'b0;
        cpu_cacheable = 1'b1;
        mem_rdata = 32'b0;
        mem_ready = 1'b0;
        mem_error = 1'b0;
        failures = 0;
        for (index = 0; index < 128; index = index + 1)
            memory[index] = 32'h2000_0000 + index;

        repeat (2) @(negedge clk);
        reset_n = 1'b1;

        cpu_access(32'h0000_0000, 1'b0, 32'b0, 4'b0, 1'b1);
        check_word(32'h2000_0000, result, "data cold miss");
        cpu_access(32'h0000_0004, 1'b0, 32'b0, 4'b0, 1'b1);
        check_word(32'h2000_0001, result, "data same-line hit");

        cpu_access(32'h0000_0004, 1'b1, 32'hAABB_CCDD, 4'b0011, 1'b1);
        check_word(32'h2000_CCDD, memory[1], "write-through memory update");
        cpu_access(32'h0000_0004, 1'b0, 32'b0, 4'b0, 1'b1);
        check_word(32'h2000_CCDD, result, "write-through cache update");

        cpu_access(32'h0000_0044, 1'b1, 32'h1234_5678, 4'b1111, 1'b0);
        check_word(32'h1234_5678, memory[17], "non-cacheable write");

        @(negedge clk);
        invalidate_all = 1'b1;
        @(negedge clk);
        invalidate_all = 1'b0;
        cpu_access(32'h0000_0000, 1'b0, 32'b0, 4'b0, 1'b1);
        check_word(32'h2000_0000, result, "invalidate causes refill");

        // A memory write response may assert READY and ERROR together. ERROR
        // must win, so neither memory nor the cached line may be updated.
        cpu_access(32'h0000_0004, 1'b0, 32'b0, 4'b0, 1'b1);
        expected_word = memory[1];
        arm_write_ready_error();
        cpu_access(32'h0000_0004, 1'b1, 32'hDEAD_BEEF, 4'b1111, 1'b1);
        check_error(1'b1, "ready+error write returned error");
        check_word(expected_word, memory[1],
                   "ready+error write leaves memory unchanged");
        cpu_access(32'h0000_0004, 1'b0, 32'b0, 4'b0, 1'b1);
        check_word(expected_word, result,
                   "ready+error write leaves cache unchanged");

        // Leave line B valid in index 0, then fail the replacement fill for
        // line A. B must be invalidated at fill start, not falsely hit on the
        // single word copied from A's failed fill.
        cpu_access(32'h0000_0100, 1'b0, 32'b0, 4'b0, 1'b1);
        check_word(32'h2000_0040, result, "mid-fill setup line B");
        arm_fill_error_after(1);
        cpu_access(32'h0000_0000, 1'b0, 32'b0, 4'b0, 1'b1);
        check_error(1'b1, "mid-fill error returned");
        fill_error_armed = 1'b0;
        misses_before = miss_count;
        hits_before = hit_count;
        cpu_access(32'h0000_0100, 1'b0, 32'b0, 4'b0, 1'b1);
        check_word(32'h2000_0040, result,
                   "mid-fill error leaves no false hit");
        if ((miss_count !== misses_before + 1) ||
            (hit_count !== hits_before)) begin
            $display("FAIL: mid-fill error counts hit=%0d/%0d miss=%0d/%0d",
                     hit_count, hits_before, miss_count, misses_before);
            failures = failures + 1;
        end

        if (failures == 0)
            $display("PASS: m3_data_cache");
        else
            $display("FAIL: m3_data_cache (%0d failures)", failures);
        $finish;
    end
endmodule

