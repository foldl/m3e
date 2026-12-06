`timescale 1ns/1ps

module tb_m3_apb_burst_adapter;
    reg clk;
    reg reset_n;

    reg         burst_req;
    reg [31:0]  burst_addr;
    reg         burst_we;
    reg [3:0]   burst_len;
    reg [127:0] burst_wdata;
    reg [15:0]  burst_wstrb;
    wire [127:0] burst_rdata;
    wire         burst_ready;
    wire         burst_error;

    wire        psel;
    wire        penable;
    wire        pwrite;
    wire [31:0] paddr;
    wire [31:0] pwdata;
    wire [3:0]  pstrb;
    wire        pready;
    wire [31:0] prdata;
    wire        pslverr;

    integer failures;
    integer timeout;
    integer apb_transfers;
    reg [31:0] result;

    m3_apb_burst_adapter dut (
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
        .m_apb_psel(psel),
        .m_apb_penable(penable),
        .m_apb_pwrite(pwrite),
        .m_apb_paddr(paddr),
        .m_apb_pwdata(pwdata),
        .m_apb_pstrb(pstrb),
        .m_apb_pready(pready),
        .m_apb_prdata(prdata),
        .m_apb_pslverr(pslverr)
    );

    m3_apb_test_reg peripheral (
        .clk(clk),
        .reset_n(reset_n),
        .psel(psel),
        .penable(penable),
        .pwrite(pwrite),
        .paddr(paddr),
        .pwdata(pwdata),
        .pstrb(pstrb),
        .pready(pready),
        .prdata(prdata),
        .pslverr(pslverr)
    );

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (reset_n && psel && penable && pready)
            apb_transfers = apb_transfers + 1;
    end

    task issue;
        input        write_enable;
        input [31:0] address;
        input [3:0]  length;
        input [31:0] write_data;
        input [3:0]  write_strobes;
        begin
            @(negedge clk);
            burst_req = 1'b1;
            burst_we = write_enable;
            burst_addr = address;
            burst_len = length;
            burst_wdata = {96'b0, write_data};
            burst_wstrb = {12'b0, write_strobes};
        end
    endtask

    task wait_completion;
        begin
            timeout = 0;
            while (!burst_ready && !burst_error && (timeout < 100)) begin
                @(negedge clk);
                timeout = timeout + 1;
            end
            if (timeout >= 100) begin
                $display("FAIL: APB burst adapter timeout");
                failures = failures + 1;
            end
        end
    endtask

    task release_request;
        begin
            @(negedge clk);
            burst_req = 1'b0;
            burst_we = 1'b0;
            burst_addr = 32'b0;
            burst_len = 4'b0;
            burst_wdata = 128'b0;
            burst_wstrb = 16'b0;
            @(negedge clk);
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        burst_req = 1'b0;
        burst_addr = 32'b0;
        burst_we = 1'b0;
        burst_len = 4'b0;
        burst_wdata = 128'b0;
        burst_wstrb = 16'b0;
        failures = 0;
        timeout = 0;
        apb_transfers = 0;
        result = 32'b0;

        repeat (3) @(negedge clk);
        reset_n = 1'b1;
        repeat (2) @(negedge clk);

        issue(1'b1, 32'hE004_0000, 4'd0,
              32'h1234_5678, 4'hA);
        wait_completion;
        if (!burst_ready || burst_error || (apb_transfers != 1)) begin
            $display("FAIL: legal APB burst write ready=%b error=%b transfers=%0d",
                     burst_ready, burst_error, apb_transfers);
            failures = failures + 1;
        end
        release_request;

        issue(1'b0, 32'hE004_0000, 4'd0, 32'b0, 4'b0);
        wait_completion;
        result = burst_rdata[31:0];
        if (!burst_ready || burst_error ||
            (result !== 32'h1200_5600) ||
            (apb_transfers != 2)) begin
            $display("FAIL: legal APB burst read data=%08h ready=%b error=%b",
                     result, burst_ready, burst_error);
            failures = failures + 1;
        end
        release_request;

        // APB has no burst payload. Reject a multi-beat request before it can
        // create any APB SETUP/ACCESS phase.
        issue(1'b1, 32'hE004_0000, 4'd1,
              32'hDEAD_BEEF, 4'hF);
        wait_completion;
        if (burst_ready || !burst_error || (apb_transfers != 2)) begin
            $display("FAIL: multi-beat APB mapping ready=%b error=%b transfers=%0d",
                     burst_ready, burst_error, apb_transfers);
            failures = failures + 1;
        end
        release_request;

        if (failures == 0)
            $display("PASS: m3_apb_burst_adapter");
        else
            $display("FAIL: m3_apb_burst_adapter (%0d failures)", failures);
        $finish;
    end
endmodule
