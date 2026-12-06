`timescale 1ns/1ps

module tb_m3_instruction_cache;
    reg clk;
    reg reset_n;
    reg cache_enable;

    reg maint_req;
    reg [1:0] maint_op;
    reg maint_all;
    reg [31:0] maint_addr;
    wire maint_ready;
    wire maint_error;

    reg cpu_req;
    reg [31:0] cpu_addr;
    reg cpu_cacheable;
    wire [31:0] cpu_rdata;
    wire cpu_ready;
    wire cpu_error;

    wire burst_req;
    wire [31:0] burst_addr;
    wire burst_we;
    wire [3:0] burst_len;
    wire [127:0] burst_wdata;
    wire [15:0] burst_wstrb;
    reg [127:0] burst_rdata;
    reg burst_ready;
    reg burst_error;

    wire [31:0] hit_count;
    wire [31:0] miss_count;

    reg [31:0] memory [0:255];
    reg [3:0] wait_cycles;
    reg [3:0] wait_count;
    reg request_seen;
    integer error_remaining;
    integer bus_count;
    integer failures;
    integer wait_cycles_cpu;
    integer index;

    reg [31:0] held_addr;
    reg held_we;
    reg [3:0] held_len;
    reg [127:0] held_wdata;
    reg [15:0] held_wstrb;

    reg [31:0] result;
    reg error_result;
    reg maint_error_result;

    m3_instruction_cache #(
        .INDEX_BITS(4)
    ) dut (
        .clk(clk),
        .reset_n(reset_n),
        .cache_enable(cache_enable),
        .maint_req(maint_req),
        .maint_op(maint_op),
        .maint_all(maint_all),
        .maint_addr(maint_addr),
        .maint_ready(maint_ready),
        .maint_error(maint_error),
        .cpu_req(cpu_req),
        .cpu_addr(cpu_addr),
        .cpu_cacheable(cpu_cacheable),
        .cpu_rdata(cpu_rdata),
        .cpu_ready(cpu_ready),
        .cpu_error(cpu_error),
        .burst_req(burst_req),
        .burst_addr(burst_addr),
        .burst_we(burst_we),
        .burst_len(burst_len),
        .burst_wdata(burst_wdata),
        .burst_wstrb(burst_wstrb),
        .burst_rdata(burst_rdata),
        .burst_ready(burst_ready),
        .burst_error(burst_error),
        .hit_count(hit_count),
        .miss_count(miss_count)
    );

    always #5 clk = ~clk;

    // Test-local held-burst memory responder.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            burst_rdata <= 128'b0;
            burst_ready <= 1'b0;
            burst_error <= 1'b0;
            wait_count <= 4'd0;
            request_seen <= 1'b0;
            error_remaining <= 0;
            bus_count <= 0;
            held_addr <= 32'b0;
            held_we <= 1'b0;
            held_len <= 4'b0;
            held_wdata <= 128'b0;
            held_wstrb <= 16'b0;
        end else begin
            burst_ready <= 1'b0;
            burst_error <= 1'b0;
            if (!burst_req) begin
                wait_count <= 4'd0;
                request_seen <= 1'b0;
            end else if (!request_seen) begin
                request_seen <= 1'b1;
                held_addr <= burst_addr;
                held_we <= burst_we;
                held_len <= burst_len;
                held_wdata <= burst_wdata;
                held_wstrb <= burst_wstrb;
                wait_count <= 4'd0;
            end else begin
                if ((burst_addr !== held_addr) ||
                    (burst_we !== held_we) ||
                    (burst_len !== held_len) ||
                    (burst_wdata !== held_wdata) ||
                    (burst_wstrb !== held_wstrb)) begin
                    $display("FAIL: burst command changed while held");
                    failures = failures + 1;
                end
                if (wait_count < wait_cycles) begin
                    wait_count <= wait_count + 4'd1;
                end else begin
                    bus_count = bus_count + 1;
                    if (error_remaining != 0) begin
                        burst_error <= 1'b1;
                        error_remaining = error_remaining - 1;
                    end else begin
                        for (index = 0; index < 4; index = index + 1) begin
                            if (index <= burst_len)
                                burst_rdata[(index * 32) +: 32] <=
                                    memory[burst_addr[9:2] + index];
                        end
                        if ($test$plusargs("TRACE"))
                            $display("TRACE burst addr=%08h len=%0d data=%08h %08h %08h %08h",
                                     burst_addr, burst_len,
                                     memory[burst_addr[9:2]],
                                     memory[burst_addr[9:2] + 1],
                                     memory[burst_addr[9:2] + 2],
                                     memory[burst_addr[9:2] + 3]);
                        burst_ready <= 1'b1;
                    end
                    request_seen <= 1'b0;
                    wait_count <= 4'd0;
                end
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
            wait_cycles_cpu = 0;
            while (!cpu_ready && !cpu_error && (wait_cycles_cpu < 100)) begin
                @(negedge clk);
                wait_cycles_cpu = wait_cycles_cpu + 1;
            end
            if (wait_cycles_cpu == 100) begin
                $display("FAIL: CPU timeout at %08h", address);
                failures = failures + 1;
            end
            result = cpu_rdata;
            error_result = cpu_error;
            cpu_req = 1'b0;
            @(negedge clk);
        end
    endtask

    task do_maint;
        input [1:0] operation;
        input all_lines;
        input [31:0] address;
        begin
            @(negedge clk);
            maint_op = operation;
            maint_all = all_lines;
            maint_addr = address;
            maint_req = 1'b1;
            wait_cycles_cpu = 0;
            while (!maint_ready && !maint_error &&
                   (wait_cycles_cpu < 100)) begin
                @(negedge clk);
                wait_cycles_cpu = wait_cycles_cpu + 1;
            end
            maint_error_result = maint_error;
            if (wait_cycles_cpu == 100) begin
                $display("FAIL: maintenance timeout");
                failures = failures + 1;
            end
            @(negedge clk);
            maint_req = 1'b0;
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

    task check_bus_count;
        input integer expected;
        input [255:0] label;
        begin
            if (bus_count !== expected) begin
                $display("FAIL: %0s expected=%0d actual=%0d",
                         label, expected, bus_count);
                failures = failures + 1;
            end
        end
    endtask

    task check_error;
        input expected;
        input [255:0] label;
        begin
            if (error_result !== expected) begin
                $display("FAIL: %0s expected=%b actual=%b",
                         label, expected, error_result);
                failures = failures + 1;
            end
        end
    endtask

    integer bus_before;

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        cache_enable = 1'b1;
        maint_req = 1'b0;
        maint_op = 2'b00;
        maint_all = 1'b0;
        maint_addr = 32'b0;
        cpu_req = 1'b0;
        cpu_addr = 32'b0;
        cpu_cacheable = 1'b1;
        burst_rdata = 128'b0;
        burst_ready = 1'b0;
        burst_error = 1'b0;
        wait_cycles = 4'd2;
        failures = 0;
        for (index = 0; index < 256; index = index + 1)
            memory[index] = 32'h1000_0000 + index;

        repeat (2) @(negedge clk);
        reset_n = 1'b1;

        // A cold miss requests the complete 16-byte line in one burst.
        cpu_access(32'h0000_0000, 1'b1);
        check_word(32'h1000_0000, result, "cold line fill");
        check_error(1'b0, "cold line fill error");
        check_bus_count(1, "cold line fill burst count");
        if ((held_len !== 4'd3) || held_addr !== 32'h0000_0000 ||
            held_we !== 1'b0) begin
            $display("FAIL: cold fill burst contract");
            failures = failures + 1;
        end

        bus_before = bus_count;
        cpu_access(32'h0000_000c, 1'b1);
        check_word(32'h1000_0003, result, "same-line hit word 3");
        check_bus_count(bus_before, "same-line hit has no bus traffic");

        // Both conflicts fit. Recency then chooses the LRU way for line C.
        bus_before = bus_count;
        cpu_access(32'h0000_0100, 1'b1);
        check_word(32'h1000_0040, result, "associative line B fill");
        check_bus_count(bus_before + 1, "line B miss burst");
        bus_before = bus_count;
        cpu_access(32'h0000_0000, 1'b1);
        check_word(32'h1000_0000, result, "associative line A hit");
        check_bus_count(bus_before, "line A associative hit");
        bus_before = bus_count;
        cpu_access(32'h0000_0200, 1'b1);
        check_word(32'h1000_0080, result, "LRU line C fill");
        check_bus_count(bus_before + 1, "line C replacement burst");
        bus_before = bus_count;
        cpu_access(32'h0000_0000, 1'b1);
        check_word(32'h1000_0000, result, "MRU line A survives");
        check_bus_count(bus_before, "line A remains resident");
        bus_before = bus_count;
        cpu_access(32'h0000_0100, 1'b1);
        check_word(32'h1000_0040, result, "LRU line B refills");
        check_bus_count(bus_before + 1, "line B was evicted");

        // Non-cacheable and disabled accesses use a single-beat bypass.
        bus_before = bus_count;
        cpu_access(32'h0000_0208, 1'b0);
        check_word(32'h1000_0082, result, "non-cacheable bypass");
        check_bus_count(bus_before + 1, "bypass bus transaction");
        if ((held_len !== 4'd0) || (held_we !== 1'b0)) begin
            $display("FAIL: bypass burst length/type");
            failures = failures + 1;
        end
        cache_enable = 1'b0;
        bus_before = bus_count;
        cpu_access(32'h0000_0000, 1'b1);
        check_word(32'h1000_0000, result, "cache-disabled bypass");
        check_bus_count(bus_before + 1, "cache-disabled transaction");
        cache_enable = 1'b1;

        // Clean is a no-op for I-cache. Exact-line invalidate preserves a
        // different tag in the same set.
        bus_before = bus_count;
        do_maint(2'b00, 1'b0, 32'h0000_0000);
        check_bus_count(bus_before, "I-cache clean has no bus traffic");
        if (maint_error_result !== 1'b0) begin
            $display("FAIL: I-cache clean reported error");
            failures = failures + 1;
        end
        do_maint(2'b01, 1'b0, 32'h0000_0100);
        bus_before = bus_count;
        cpu_access(32'h0000_0000, 1'b1);
        check_word(32'h1000_0000, result, "line A survives B invalidate");
        check_bus_count(bus_before, "line A remained valid");
        cpu_access(32'h0000_0100, 1'b1);
        check_word(32'h1000_0040, result, "line B refills after invalidate");
        check_bus_count(bus_before + 1, "line B invalidate refill");

        do_maint(2'b10, 1'b0, 32'h0000_0000);
        bus_before = bus_count;
        cpu_access(32'h0000_0000, 1'b1);
        check_word(32'h1000_0000, result, "line A refills after CI");
        check_bus_count(bus_before + 1, "line A CI caused refill");

        do_maint(2'b01, 1'b1, 32'b0);
        bus_before = bus_count;
        cpu_access(32'h0000_0100, 1'b1);
        check_word(32'h1000_0040, result, "invalidate all refill");
        check_bus_count(bus_before + 1, "invalidate all removed line");

        // A replacement fill error leaves the old resident line valid, while
        // the failing access returns an error and installs no new line.
        cpu_access(32'h0000_0000, 1'b1);
        error_remaining = 1;
        bus_before = bus_count;
        cpu_access(32'h0000_0300, 1'b1);
        check_error(1'b1, "fill burst error");
        error_remaining = 0;
        bus_before = bus_count;
        cpu_access(32'h0000_0000, 1'b1);
        check_word(32'h1000_0000, result, "resident line survives fill error");
        check_bus_count(bus_before, "resident line not falsely evicted");
        cpu_access(32'h0000_0300, 1'b1);
        check_word(32'h1000_00c0, result, "failed fill retried successfully");

        error_remaining = 1;
        cpu_access(32'h0000_0400, 1'b0);
        check_error(1'b1, "bypass burst error");
        error_remaining = 0;

        if (failures == 0)
            $display("PASS: m3_instruction_cache");
        else
            $display("FAIL: m3_instruction_cache (%0d failures)", failures);
        $finish;
    end
endmodule
