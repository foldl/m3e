`timescale 1ns/1ps

module tb_m3_data_cache;
    reg clk;
    reg reset_n;
    reg cache_enable;
    reg write_policy;

    reg maint_req;
    reg [1:0] maint_op;
    reg maint_all;
    reg [31:0] maint_addr;
    wire maint_ready;
    wire maint_error;

    reg cpu_req;
    reg [31:0] cpu_addr;
    reg cpu_we;
    reg [31:0] cpu_wdata;
    reg [3:0] cpu_wstrb;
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

    reg [31:0] memory [0:4095];
    reg [3:0] wait_cycles;
    reg [3:0] wait_count;
    reg request_seen;
    integer error_remaining;
    integer error_skip_remaining;
    integer bus_count;
    integer failures;
    integer wait_cycles_cpu;
    integer index;
    integer beat;
    integer byte_index;

    reg [31:0] held_addr;
    reg held_we;
    reg [3:0] held_len;
    reg [127:0] held_wdata;
    reg [15:0] held_wstrb;

    reg [31:0] bus_addr_log [0:127];
    reg bus_we_log [0:127];
    reg [3:0] bus_len_log [0:127];
    reg [127:0] bus_wdata_log [0:127];
    reg [15:0] bus_wstrb_log [0:127];

    reg [31:0] result;
    reg error_result;
    reg maint_error_result;
    integer bus_before;
    integer ptr;

    m3_data_cache #(
        .INDEX_BITS(4)
    ) dut (
        .clk(clk),
        .reset_n(reset_n),
        .cache_enable(cache_enable),
        .write_policy(write_policy),
        .maint_req(maint_req),
        .maint_op(maint_op),
        .maint_all(maint_all),
        .maint_addr(maint_addr),
        .maint_ready(maint_ready),
        .maint_error(maint_error),
        .cpu_req(cpu_req),
        .cpu_addr(cpu_addr),
        .cpu_we(cpu_we),
        .cpu_wdata(cpu_wdata),
        .cpu_wstrb(cpu_wstrb),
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

    // Test-local held-burst memory responder with event logging.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            burst_rdata <= 128'b0;
            burst_ready <= 1'b0;
            burst_error <= 1'b0;
            wait_count <= 4'd0;
            request_seen <= 1'b0;
            error_remaining <= 0;
            error_skip_remaining <= 0;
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
                    $display("FAIL: burst command changed while held at %0t:",
                             $time);
                    $display("  addr %08h/%08h we %b/%b len %0d/%0d",
                             held_addr, burst_addr, held_we, burst_we,
                             held_len, burst_len);
                    $display("  wdata %032h/%032h wstrb %04h/%04h",
                             held_wdata, burst_wdata,
                             held_wstrb, burst_wstrb);
                    failures = failures + 1;
                end
                if (wait_count < wait_cycles) begin
                    wait_count <= wait_count + 4'd1;
                end else begin
                    if (bus_count < 128) begin
                        bus_addr_log[bus_count] = burst_addr;
                        bus_we_log[bus_count] = burst_we;
                        bus_len_log[bus_count] = burst_len;
                        bus_wdata_log[bus_count] = burst_wdata;
                        bus_wstrb_log[bus_count] = burst_wstrb;
                    end
                    if ($test$plusargs("TRACE"))
                        $display("BUS %0t event=%0d we=%b len=%0d addr=%08h error=%0d",
                                 $time, bus_count, burst_we, burst_len,
                                 burst_addr, error_remaining != 0);
                    bus_count = bus_count + 1;
                    if (error_skip_remaining != 0) begin
                        error_skip_remaining = error_skip_remaining - 1;
                        if (burst_we) begin
                            for (beat = 0; beat < 4; beat = beat + 1) begin
                                if (beat <= burst_len) begin
                                    ptr = burst_addr[13:2] + beat;
                                    for (byte_index = 0; byte_index < 4;
                                         byte_index = byte_index + 1) begin
                                        if (burst_wstrb[(beat * 4) +
                                                        byte_index])
                                            memory[ptr][(byte_index * 8) +: 8]
                                                <= burst_wdata[(beat * 32) +
                                                               (byte_index * 8)
                                                               +: 8];
                                    end
                                end
                            end
                        end
                        for (beat = 0; beat < 4; beat = beat + 1) begin
                            if (beat <= burst_len)
                                burst_rdata[(beat * 32) +: 32] <=
                                    memory[burst_addr[13:2] + beat];
                        end
                        burst_ready <= 1'b1;
                    end else if (error_remaining != 0) begin
                        burst_error <= 1'b1;
                        error_remaining = error_remaining - 1;
                    end else begin
                        if (burst_we) begin
                            for (beat = 0; beat < 4; beat = beat + 1) begin
                                if (beat <= burst_len) begin
                                    ptr = burst_addr[13:2] + beat;
                                    for (byte_index = 0; byte_index < 4;
                                         byte_index = byte_index + 1) begin
                                        if (burst_wstrb[(beat * 4) +
                                                        byte_index])
                                            memory[ptr][(byte_index * 8) +: 8]
                                                <= burst_wdata[(beat * 32) +
                                                               (byte_index * 8)
                                                               +: 8];
                                    end
                                end
                            end
                        end
                        for (beat = 0; beat < 4; beat = beat + 1) begin
                            if (beat <= burst_len)
                                burst_rdata[(beat * 32) +: 32] <=
                                    memory[burst_addr[13:2] + beat];
                        end
                        burst_ready <= 1'b1;
                    end
                    request_seen <= 1'b0;
                    wait_count <= 4'd0;
                end
            end
        end
    end

    task cpu_read;
        input [31:0] address;
        input cacheable;
        begin
            @(negedge clk);
            cpu_addr = address;
            cpu_we = 1'b0;
            cpu_wdata = 32'b0;
            cpu_wstrb = 4'b0;
            cpu_cacheable = cacheable;
            cpu_req = 1'b1;
            wait_cycles_cpu = 0;
            while (!cpu_ready && !cpu_error && (wait_cycles_cpu < 150)) begin
                @(negedge clk);
                wait_cycles_cpu = wait_cycles_cpu + 1;
            end
            if (wait_cycles_cpu == 150) begin
                $display("FAIL: CPU read timeout at %08h", address);
                failures = failures + 1;
            end
            result = cpu_rdata;
            error_result = cpu_error;
            cpu_req = 1'b0;
            @(negedge clk);
        end
    endtask

    task cpu_write;
        input [31:0] address;
        input [31:0] data;
        input [3:0] strobes;
        input cacheable;
        begin
            @(negedge clk);
            cpu_addr = address;
            cpu_we = 1'b1;
            cpu_wdata = data;
            cpu_wstrb = strobes;
            cpu_cacheable = cacheable;
            cpu_req = 1'b1;
            wait_cycles_cpu = 0;
            while (!cpu_ready && !cpu_error && (wait_cycles_cpu < 150)) begin
                @(negedge clk);
                wait_cycles_cpu = wait_cycles_cpu + 1;
            end
            if (wait_cycles_cpu == 150) begin
                $display("FAIL: CPU write timeout at %08h", address);
                failures = failures + 1;
            end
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
                   (wait_cycles_cpu < 150)) begin
                @(negedge clk);
                wait_cycles_cpu = wait_cycles_cpu + 1;
            end
            maint_error_result = maint_error;
            if (wait_cycles_cpu == 150) begin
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

    task check_bus_event;
        input integer event_index;
        input expected_we;
        input [3:0] expected_len;
        input [31:0] expected_addr;
        input [255:0] label;
        begin
            if ((bus_we_log[event_index] !== expected_we) ||
                (bus_len_log[event_index] !== expected_len) ||
                (bus_addr_log[event_index] !== expected_addr)) begin
                $display("FAIL: %0s event=%0d we=%b len=%0d addr=%08h",
                         label, event_index, bus_we_log[event_index],
                         bus_len_log[event_index],
                         bus_addr_log[event_index]);
                failures = failures + 1;
            end
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        cache_enable = 1'b1;
        write_policy = 1'b1;
        maint_req = 1'b0;
        maint_op = 2'b00;
        maint_all = 1'b0;
        maint_addr = 32'b0;
        cpu_req = 1'b0;
        cpu_addr = 32'b0;
        cpu_we = 1'b0;
        cpu_wdata = 32'b0;
        cpu_wstrb = 4'b0;
        cpu_cacheable = 1'b1;
        burst_rdata = 128'b0;
        burst_ready = 1'b0;
        burst_error = 1'b0;
        wait_cycles = 4'd2;
        failures = 0;
        for (index = 0; index < 4096; index = index + 1)
            memory[index] = 32'h2000_0000 + index;

        repeat (2) @(negedge clk);
        reset_n = 1'b1;

        // Cold read fills a complete line. A write-back write hit has no bus
        // traffic and leaves memory unchanged.
        bus_before = bus_count;
        cpu_read(32'h0000_0000, 1'b1);
        check_word(32'h2000_0000, result, "data cold line fill");
        check_bus_count(bus_before + 1, "data cold fill burst");
        check_bus_event(bus_before, 1'b0, 4'd3, 32'h0000_0000,
                        "data cold fill shape");
        bus_before = bus_count;
        cpu_write(32'h0000_0004, 32'hAABB_CCDD, 4'b1111, 1'b1);
        check_error(1'b0, "WB write hit success");
        check_bus_count(bus_before, "WB write hit has no bus traffic");
        check_word(32'h2000_0001, memory[1], "WB write preserves memory");
        cpu_write(32'h0000_0004, 32'h0000_8899, 4'b0011, 1'b1);
        bus_before = bus_count;
        cpu_read(32'h0000_0004, 1'b1);
        check_word(32'hAABB_8899, result, "WB partial write reads dirty data");
        check_bus_count(bus_before, "WB dirty hit has no bus traffic");

        // Keep both ways occupied; then evict the dirty LRU line. The
        // writeback must be one full burst before the replacement fill.
        cpu_write(32'h0000_0008, 32'h1234_5678, 4'b1111, 1'b1);
        cpu_read(32'h0000_0100, 1'b1);
        check_word(32'h2000_0040, result, "associative line B fill");
        cpu_write(32'h0000_0000, 32'hCAFE_0000, 4'b1111, 1'b1);
        cpu_read(32'h0000_0100, 1'b1);
        check_word(32'h2000_0040, result, "line B hit makes A LRU");
        bus_before = bus_count;
        cpu_read(32'h0000_0200, 1'b1);
        check_word(32'h2000_0080, result, "replacement line C fill");
        check_bus_count(bus_before + 2,
                        "dirty eviction and fill use two bursts");
        check_bus_event(bus_before, 1'b1, 4'd3, 32'h0000_0000,
                        "dirty eviction shape");
        check_bus_event(bus_before + 1, 1'b0, 4'd3, 32'h0000_0200,
                        "fill follows dirty writeback");
        check_word(32'hCAFE_0000, memory[0],
                   "dirty eviction writes word 0");
        check_word(32'hAABB_8899, memory[1],
                   "dirty eviction writes word 1");
        check_word(32'h1234_5678, memory[2],
                   "dirty eviction writes word 2");
        if (bus_wdata_log[bus_before][31:0] !== 32'hCAFE_0000 ||
            bus_wdata_log[bus_before][63:32] !== 32'hAABB_8899 ||
            bus_wdata_log[bus_before][95:64] !== 32'h1234_5678 ||
            bus_wdata_log[bus_before][127:96] !== 32'h2000_0003 ||
            bus_wstrb_log[bus_before] !== 16'hFFFF) begin
            $display("FAIL: dirty eviction payload");
            failures = failures + 1;
        end

        // A WB write miss allocates after the fill and does not issue a second
        // word write. The dirty line is visible to a following read.
        bus_before = bus_count;
        cpu_write(32'h0000_0400, 32'h5566_7788, 4'b1111, 1'b1);
        check_error(1'b0, "WB write miss success");
        check_bus_count(bus_before + 1, "WB write miss fill only");
        check_word(32'h2000_0100, memory[256],
                   "WB write miss keeps memory unchanged");
        bus_before = bus_count;
        cpu_read(32'h0000_0400, 1'b1);
        check_word(32'h5566_7788, result, "WB write allocate data");
        check_bus_count(bus_before, "WB write allocate read hit");

        // A write miss with a dirty LRU victim writes the victim first, fills
        // the replacement line, then merges the new CPU write without another
        // memory write.
        do_maint(2'b01, 1'b1, 32'b0);
        cpu_read(32'h0000_0c00, 1'b1);
        cpu_write(32'h0000_0c00, 32'hC0C0_0000, 4'b1111, 1'b1);
        cpu_read(32'h0000_0d00, 1'b1);
        cpu_write(32'h0000_0c00, 32'hC0C0_1111, 4'b1111, 1'b1);
        cpu_read(32'h0000_0d00, 1'b1);
        bus_before = bus_count;
        cpu_write(32'h0000_0e00, 32'hE0E0_0000, 4'b1111, 1'b1);
        check_error(1'b0, "WB dirty write miss success");
        check_bus_count(bus_before + 2,
                        "write miss eviction and fill bursts");
        check_bus_event(bus_before, 1'b1, 4'd3, 32'h0000_0c00,
                        "write miss dirty victim writeback");
        check_bus_event(bus_before + 1, 1'b0, 4'd3, 32'h0000_0e00,
                        "write miss replacement fill");
        check_word(32'hC0C0_1111, memory[768],
                   "write miss flushed victim");
        check_word(32'h2000_0380, memory[896],
                   "write miss did not write memory early");
        bus_before = bus_count;
        cpu_read(32'h0000_0e00, 1'b1);
        check_word(32'hE0E0_0000, result, "dirty write allocation data");
        check_bus_count(bus_before, "dirty write allocation read hit");

        // Write-through hit: memory and cache both update with a single-beat
        // bus write. WT write miss bypasses without allocating.
        do_maint(2'b01, 1'b1, 32'b0);
        write_policy = 1'b0;
        cpu_read(32'h0000_0800, 1'b1);
        check_word(32'h2000_0200, result, "WT line fill");
        bus_before = bus_count;
        cpu_write(32'h0000_0804, 32'h1122_3344, 4'b1111, 1'b1);
        check_error(1'b0, "WT write hit success");
        check_bus_count(bus_before + 1, "WT hit sends one bus write");
        check_bus_event(bus_before, 1'b1, 4'd0, 32'h0000_0804,
                        "WT hit bus shape");
        check_word(32'h1122_3344, memory[513],
                   "WT write updates memory");
        bus_before = bus_count;
        cpu_read(32'h0000_0804, 1'b1);
        check_word(32'h1122_3344, result, "WT write updates cache");
        check_bus_count(bus_before, "WT updated cache read is a hit");
        bus_before = bus_count;
        cpu_write(32'h0000_0908, 32'h99AA_BBCC, 4'b1111, 1'b1);
        check_error(1'b0, "WT write miss success");
        check_bus_count(bus_before + 1, "WT miss bypasses without fill");
        check_bus_event(bus_before, 1'b1, 4'd0, 32'h0000_0908,
                        "WT miss bus shape");
        check_word(32'h99AA_BBCC, memory[578],
                   "WT write miss updates memory");

        // Restore write-back and verify line maintenance.
        write_policy = 1'b1;
        cpu_read(32'h0000_0010, 1'b1);
        cpu_write(32'h0000_0010, 32'hDEAD_1000, 4'b1111, 1'b1);
        bus_before = bus_count;
        do_maint(2'b00, 1'b0, 32'h0000_0010);
        check_bus_count(bus_before + 1, "clean line writes dirty burst");
        if (maint_error_result !== 1'b0) begin
            $display("FAIL: clean line reported error");
            failures = failures + 1;
        end
        check_word(32'hDEAD_1000, memory[4], "clean line memory update");
        bus_before = bus_count;
        do_maint(2'b00, 1'b0, 32'h0000_0010);
        check_bus_count(bus_before, "second clean has no bus traffic");

        cpu_write(32'h0000_0014, 32'hBEEF_2000, 4'b1111, 1'b1);
        bus_before = bus_count;
        do_maint(2'b10, 1'b0, 32'h0000_0010);
        check_bus_count(bus_before + 1, "CI line writes dirty burst");
        cpu_read(32'h0000_0014, 1'b1);
        check_word(32'hBEEF_2000, result, "CI line refills clean data");
        check_bus_count(bus_before + 2, "CI line invalidates after clean");

        cpu_write(32'h0000_0018, 32'hA5A5_3000, 4'b1111, 1'b1);
        bus_before = bus_count;
        do_maint(2'b01, 1'b0, 32'h0000_0010);
        check_bus_count(bus_before, "invalidate discards without writeback");
        cpu_read(32'h0000_0018, 1'b1);
        check_word(32'h2000_0006, result,
                   "invalidate discarded dirty data");

        // Clean-all writeback error preserves the dirty line. Retrying clean
        // succeeds, and a repeated clean confirms the dirty bit cleared.
        cpu_write(32'h0000_0020, 32'hF00D_4000, 4'b1111, 1'b1);
        error_remaining = 1;
        do_maint(2'b00, 1'b1, 32'b0);
        if (maint_error_result !== 1'b1) begin
            $display("FAIL: clean-all error not reported");
            failures = failures + 1;
        end
        error_remaining = 0;
        bus_before = bus_count;
        cpu_read(32'h0000_0020, 1'b1);
        check_word(32'hF00D_4000, result, "clean error preserves dirty line");
        check_bus_count(bus_before, "preserved dirty line still hits");
        bus_before = bus_count;
        do_maint(2'b00, 1'b1, 32'b0);
        check_bus_count(bus_before + 1,
                        "clean-all retry writes dirty line");
        bus_before = bus_count;
        do_maint(2'b00, 1'b1, 32'b0);
        check_bus_count(bus_before, "clean-all second pass is clean");

        // Clean-invalidate all writes every dirty line, then invalidates the
        // whole array only after all writebacks succeed.
        cpu_write(32'h0000_0500, 32'h5151_0000, 4'b1111, 1'b1);
        cpu_write(32'h0000_0510, 32'h5151_1000, 4'b1111, 1'b1);
        bus_before = bus_count;
        do_maint(2'b10, 1'b1, 32'b0);
        check_bus_count(bus_before + 2,
                        "clean-invalidate-all writes two dirty lines");
        cpu_read(32'h0000_0500, 1'b1);
        check_word(32'h5151_0000, result, "CI-all line 0 refills");
        cpu_read(32'h0000_0510, 1'b1);
        check_word(32'h5151_1000, result, "CI-all line 1 refills");

        // Dirty eviction error must retain the victim and return CPU error.
        do_maint(2'b01, 1'b1, 32'b0);
        cpu_read(32'h0000_2000, 1'b1);
        cpu_write(32'h0000_2000, 32'hD1D1_0000, 4'b1111, 1'b1);
        cpu_read(32'h0000_2100, 1'b1);
        cpu_write(32'h0000_2000, 32'hD1D1_1111, 4'b1111, 1'b1);
        cpu_read(32'h0000_2100, 1'b1);
        error_remaining = 1;
        bus_before = bus_count;
        cpu_read(32'h0000_2200, 1'b1);
        check_error(1'b1, "dirty eviction error returns CPU error");
        error_remaining = 0;
        bus_before = bus_count;
        cpu_read(32'h0000_2000, 1'b1);
        check_word(32'hD1D1_1111, result,
                   "dirty victim retained after eviction error");
        check_bus_count(bus_before, "retained victim remains a hit");

        // If the eviction succeeds but the fill fails, no replacement line is
        // installed and the old victim remains usable.
        cpu_read(32'h0000_2300, 1'b1);
        cpu_write(32'h0000_2000, 32'hD1D1_2222, 4'b1111, 1'b1);
        cpu_read(32'h0000_2300, 1'b1);
        error_skip_remaining = 1;
        error_remaining = 1;
        bus_before = bus_count;
        cpu_read(32'h0000_2400, 1'b1);
        check_error(1'b1, "post-writeback fill error");
        error_remaining = 0;
        error_skip_remaining = 0;
        check_bus_count(bus_before + 2,
                        "eviction success then fill error");
        bus_before = bus_count;
        cpu_read(32'h0000_2000, 1'b1);
        check_word(32'hD1D1_2222, result,
                   "coherent victim retained after fill error");
        check_bus_count(bus_before, "retained clean victim hits");

        // Invalid all permits a clean cold miss to test fill error recovery.
        do_maint(2'b01, 1'b1, 32'b0);
        error_remaining = 1;
        cpu_read(32'h0000_3000, 1'b1);
        check_error(1'b1, "cold fill error returns CPU error");
        error_remaining = 0;
        cpu_read(32'h0000_3000, 1'b1);
        check_word(32'h2000_0c00, result, "cold fill retry succeeds");

        if (failures == 0)
            $display("PASS: m3_data_cache");
        else
            $display("FAIL: m3_data_cache (%0d failures)", failures);
        $finish;
    end
endmodule
