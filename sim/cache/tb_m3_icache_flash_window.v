`timescale 1ns/1ps

module tb_m3_icache_flash_window;
    localparam [31:0] XIP_BASE = 32'h0001_0000;

    reg clk;
    reg reset_n;
    reg cpu_req;
    reg [31:0] cpu_addr;
    reg cpu_cacheable;
    reg cache_enable;
    wire [31:0] cpu_rdata;
    wire cpu_ready;
    wire cpu_error;
    wire [31:0] hit_count;
    wire [31:0] miss_count;

    wire burst_req;
    wire [31:0] burst_addr;
    wire burst_we;
    wire [3:0] burst_len;
    wire [127:0] burst_wdata;
    wire [15:0] burst_wstrb;
    wire [127:0] burst_rdata;
    wire burst_ready;
    wire burst_error;

    wire [31:0] ahb_haddr;
    wire [2:0] ahb_hburst;
    wire [2:0] ahb_hsize;
    wire [1:0] ahb_htrans;
    wire ahb_hwrite;
    wire [3:0] ahb_hprot;
    wire [31:0] ahb_hwdata;
    wire [3:0] ahb_hstrb;
    wire ahb_hready;
    wire ahb_hresp;
    wire [31:0] ahb_hrdata;

    reg [31:0] selected_word;
    integer failures;

    m3_instruction_cache cache (
        .clk(clk),
        .reset_n(reset_n),
        .cache_enable(cache_enable),
        .maint_req(1'b0),
        .maint_op(2'b01),
        .maint_all(1'b0),
        .maint_addr(32'b0),
        .maint_ready(),
        .maint_error(),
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

    m3_ahb_lite_burst_master #(
        .HPROT_VALUE(4'b0010)
    ) ahb (
        .clk(clk),
        .reset_n(reset_n),
        .burst_req(burst_req),
        .burst_addr(burst_addr),
        .burst_we(burst_we),
        .burst_len(burst_len),
        .burst_wdata(burst_wdata),
        .burst_wstrb(burst_wstrb),
        .burst_rdata(burst_rdata),
        .burst_ready(burst_ready),
        .burst_error(burst_error),
        .m_ahb_haddr(ahb_haddr),
        .m_ahb_hburst(ahb_hburst),
        .m_ahb_hsize(ahb_hsize),
        .m_ahb_htrans(ahb_htrans),
        .m_ahb_hwrite(ahb_hwrite),
        .m_ahb_hprot(ahb_hprot),
        .m_ahb_hwdata(ahb_hwdata),
        .m_ahb_hstrb(ahb_hstrb),
        .m_ahb_hready(ahb_hready),
        .m_ahb_hresp(ahb_hresp),
        .m_ahb_hrdata(ahb_hrdata)
    );

    // Wait-state stand-in for the W25Q64 line-buffer AHB port. The protocol
    // engine itself is covered by tb_m3_w25q64_ahb.
    always @* begin
        case ((ahb_haddr - XIP_BASE) >> 2)
            5'd0: selected_word = 32'h1122_3344;
            5'd1: selected_word = 32'h5566_7788;
            5'd2: selected_word = 32'h99AA_BBCC;
            default: selected_word = 32'hDDEE_FF00;
        endcase
    end

    reg        ahb_pending;
    reg [2:0]  ahb_wait_q;
    assign ahb_hready = !ahb_pending || (ahb_wait_q == 3'd0);
    assign ahb_hresp = 1'b0;
    assign ahb_hrdata = selected_word;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            ahb_pending <= 1'b0;
            ahb_wait_q  <= 3'd0;
        end else if (!ahb_pending) begin
            if (ahb_hready && ahb_htrans[1]) begin
                ahb_pending <= 1'b1;
                ahb_wait_q  <= 3'd3;
            end
        end else if (ahb_wait_q == 3'd0) begin
            ahb_pending <= 1'b0;
        end else begin
            ahb_wait_q <= ahb_wait_q - 3'd1;
        end
    end

    task cpu_read;
        input [31:0] address;
        output [31:0] value;
        integer timeout;
        begin
            @(negedge clk);
            cpu_addr = address;
            cpu_cacheable = 1'b1;
            cpu_req = 1'b1;
            timeout = 0;
            while (timeout < 1000) begin
                #1;
                if (cpu_ready || cpu_error)
                    timeout = 1000;
                else begin
                    @(posedge clk);
                    timeout = timeout + 1;
                end
            end
            value = cpu_rdata;
            if ((timeout >= 1000) && !cpu_ready && !cpu_error) begin
                $display("FAIL: I-cache read timeout");
                failures = failures + 1;
            end
            @(negedge clk);
            cpu_req = 1'b0;
            repeat (2) @(posedge clk);
        end
    endtask

    reg [31:0] value;

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        cpu_req = 1'b0;
        cpu_addr = 32'b0;
        cpu_cacheable = 1'b1;
        cache_enable = 1'b1;
        failures = 0;

        repeat (4) @(posedge clk);
        reset_n = 1'b1;
        repeat (2) @(posedge clk);

        cpu_read(XIP_BASE, value);
        if (value !== 32'h1122_3344) begin
            $display("INFO: first word=%08h", value);
            $display("FAIL: I-cache miss data mismatch");
            failures = failures + 1;
        end
        if (miss_count != 1) begin
            $display("FAIL: expected one flash-window line fill");
            failures = failures + 1;
        end

        cpu_read(XIP_BASE + 32'h4, value);
        if (value !== 32'h5566_7788) begin
            $display("INFO: second word=%08h", value);
            $display("FAIL: I-cache hit data mismatch");
            failures = failures + 1;
        end
        if (hit_count == 0 || miss_count != 1) begin
            $display("INFO: hits=%0d misses=%0d", hit_count, miss_count);
            $display("FAIL: second access did not hit the I-cache");
            failures = failures + 1;
        end

        // CCR.IC=0 selects a direct single-beat fetch. The fetch unit supplies
        // a halfword address; the bypass path must still return the word that
        // contains it.
        cache_enable = 1'b0;
        cpu_read(XIP_BASE + 32'h2, value);
        if (value !== 32'h1122_3344) begin
            $display("INFO: bypass halfword word=%08h", value);
            $display("FAIL: I-cache bypass data mismatch");
            failures = failures + 1;
        end
        cpu_read(XIP_BASE + 32'h6, value);
        if (value !== 32'h5566_7788) begin
            $display("INFO: second bypass word=%08h", value);
            $display("FAIL: I-cache bypass second-word mismatch");
            failures = failures + 1;
        end

        if (failures == 0)
            $display("PASS: flash XIP window cached and bypassed");
        else
            $display("FAIL: I-cache flash-window test (%0d failures)",
                     failures);
        $finish;
    end

    always #5 clk = ~clk;

    initial begin
        repeat (5000) @(posedge clk);
        $display("FAIL: I-cache flash-window global timeout");
        $finish;
    end
endmodule
