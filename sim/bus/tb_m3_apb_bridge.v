`timescale 1ns/1ps

module tb_m3_apb_bridge;
    reg clk;
    reg reset_n;
    reg cpu_req;
    reg [31:0] cpu_addr;
    reg cpu_we;
    reg [31:0] cpu_wdata;
    reg [3:0] cpu_wstrb;
    wire [31:0] cpu_rdata;
    wire cpu_ready;
    wire cpu_error;
    wire psel;
    wire penable;
    wire pwrite;
    wire [31:0] paddr;
    wire [31:0] pwdata;
    wire [3:0] pstrb;
    reg pready;
    reg [31:0] prdata;
    reg pslverr;

    integer failures;

    m3_apb_bridge dut (
        .clk(clk), .reset_n(reset_n),
        .cpu_req(cpu_req), .cpu_addr(cpu_addr), .cpu_we(cpu_we),
        .cpu_wdata(cpu_wdata), .cpu_wstrb(cpu_wstrb),
        .cpu_rdata(cpu_rdata), .cpu_ready(cpu_ready), .cpu_error(cpu_error),
        .m_apb_psel(psel), .m_apb_penable(penable), .m_apb_pwrite(pwrite),
        .m_apb_paddr(paddr), .m_apb_pwdata(pwdata), .m_apb_pstrb(pstrb),
        .m_apb_pready(pready), .m_apb_prdata(prdata),
        .m_apb_pslverr(pslverr)
    );

    always #5 clk = ~clk;

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        cpu_req = 1'b0;
        cpu_addr = 32'b0;
        cpu_we = 1'b0;
        cpu_wdata = 32'b0;
        cpu_wstrb = 4'b0;
        pready = 1'b0;
        prdata = 32'b0;
        pslverr = 1'b0;
        failures = 0;
        repeat (3) @(negedge clk);
        reset_n = 1'b1;

        // Successful write with APB wait states.
        @(negedge clk);
        cpu_req = 1'b1;
        cpu_addr = 32'hE004_0010;
        cpu_we = 1'b1;
        cpu_wdata = 32'h1234_5678;
        cpu_wstrb = 4'b0011;
        @(negedge clk);
        if ((psel !== 1'b1) || (penable !== 1'b0) || (pwrite !== 1'b1) ||
            (paddr != 32'hE004_0010) || (pwdata != 32'h1234_5678) ||
            (pstrb != 4'b0011)) begin
            $display("FAIL: APB write setup phase");
            failures = failures + 1;
        end
        if (cpu_ready || cpu_error) begin
            $display("FAIL: completion during APB setup");
            failures = failures + 1;
        end
        @(negedge clk);
        if ((psel !== 1'b1) || (penable !== 1'b1) ||
            (pwrite !== 1'b1) || (paddr != 32'hE004_0010) ||
            (pwdata != 32'h1234_5678) || (pstrb != 4'b0011)) begin
            $display("FAIL: APB write access phase");
            failures = failures + 1;
        end
        pslverr = 1'b1;
        repeat (2) @(negedge clk);
        if ((psel !== 1'b1) || (penable !== 1'b1) ||
            (paddr != 32'hE004_0010) || (pwdata != 32'h1234_5678) ||
            (pstrb != 4'b0011) || cpu_ready || cpu_error) begin
            $display("FAIL: APB write wait state");
            failures = failures + 1;
        end
        pslverr = 1'b0;
        pready = 1'b1;
        @(negedge clk);
        if ((cpu_ready !== 1'b1) || (cpu_error !== 1'b0)) begin
            $display("FAIL: APB write success ready=%b err=%b",
                     cpu_ready, cpu_error);
            failures = failures + 1;
        end
        if ((psel !== 1'b0) || (penable !== 1'b0)) begin
            $display("FAIL: APB write did not leave access phase");
            failures = failures + 1;
        end
        pready = 1'b0;
        cpu_req = 1'b0;
        @(negedge clk);
        if (cpu_ready || cpu_error) begin
            $display("FAIL: APB write success was not one cycle");
            failures = failures + 1;
        end

        // Write completed with PSLVERR asserted.
        cpu_req = 1'b1;
        cpu_addr = 32'hE004_0014;
        cpu_we = 1'b1;
        cpu_wdata = 32'hDEAD_BEEF;
        cpu_wstrb = 4'b1111;
        @(negedge clk);
        @(negedge clk);
        if ((psel !== 1'b1) || (penable !== 1'b1) ||
            (paddr != 32'hE004_0014) || (pwdata != 32'hDEAD_BEEF) ||
            (pstrb != 4'b1111)) begin
            $display("FAIL: APB write error access phase");
            failures = failures + 1;
        end
        pslverr = 1'b1;
        @(negedge clk);
        if ((psel !== 1'b1) || (penable !== 1'b1) ||
            cpu_ready || cpu_error) begin
            $display("FAIL: PSLVERR completed before PREADY");
            failures = failures + 1;
        end
        pready = 1'b1;
        @(negedge clk);
        if ((cpu_ready !== 1'b0) || (cpu_error !== 1'b1)) begin
            $display("FAIL: APB write PSLVERR ready=%b err=%b",
                     cpu_ready, cpu_error);
            failures = failures + 1;
        end
        pready = 1'b0;
        pslverr = 1'b0;
        cpu_req = 1'b0;
        @(negedge clk);
        if (cpu_ready || cpu_error) begin
            $display("FAIL: APB write error was not one cycle");
            failures = failures + 1;
        end

        // Successful read with APB wait states.
        cpu_req = 1'b1;
        cpu_addr = 32'hE004_0020;
        cpu_we = 1'b0;
        @(negedge clk);
        if ((psel !== 1'b1) || (penable !== 1'b0) || (pwrite !== 1'b0) ||
            (paddr != 32'hE004_0020) || (pstrb != 4'b0000)) begin
            $display("FAIL: APB read setup phase");
            failures = failures + 1;
        end
        @(negedge clk);
        repeat (2) @(negedge clk);
        if ((psel !== 1'b1) || (penable !== 1'b1) ||
            (paddr != 32'hE004_0020) || cpu_ready || cpu_error) begin
            $display("FAIL: APB read wait state");
            failures = failures + 1;
        end
        prdata = 32'hFEED_F00D;
        pready = 1'b1;
        @(negedge clk);
        if ((cpu_ready !== 1'b1) || (cpu_error !== 1'b0) ||
            (cpu_rdata != 32'hFEED_F00D)) begin
            $display("FAIL: APB read success ready=%b err=%b data=%08h",
                     cpu_ready, cpu_error, cpu_rdata);
            failures = failures + 1;
        end
        pready = 1'b0;
        cpu_req = 1'b0;
        @(negedge clk);
        if (cpu_ready || cpu_error) begin
            $display("FAIL: APB read success was not one cycle");
            failures = failures + 1;
        end

        // Read completed with PSLVERR asserted.
        cpu_req = 1'b1;
        cpu_addr = 32'hE004_0024;
        cpu_we = 1'b0;
        @(negedge clk);
        @(negedge clk);
        repeat (2) @(negedge clk);
        if ((psel !== 1'b1) || (penable !== 1'b1) ||
            (paddr != 32'hE004_0024) || cpu_ready || cpu_error) begin
            $display("FAIL: APB read error wait state");
            failures = failures + 1;
        end
        prdata = 32'hBAD0_0024;
        pslverr = 1'b1;
        pready = 1'b1;
        @(negedge clk);
        if ((cpu_ready !== 1'b0) || (cpu_error !== 1'b1) ||
            (cpu_rdata != 32'hBAD0_0024)) begin
            $display("FAIL: APB read PSLVERR ready=%b err=%b data=%08h",
                     cpu_ready, cpu_error, cpu_rdata);
            failures = failures + 1;
        end
        pready = 1'b0;
        pslverr = 1'b0;
        cpu_req = 1'b0;
        @(negedge clk);
        if (cpu_ready || cpu_error) begin
            $display("FAIL: APB read error was not one cycle");
            failures = failures + 1;
        end

        if (failures == 0)
            $display("PASS: m3_apb_bridge");
        else
            $display("FAIL: m3_apb_bridge (%0d failures)", failures);
        $finish;
    end
endmodule
