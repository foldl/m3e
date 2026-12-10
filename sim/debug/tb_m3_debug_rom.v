`timescale 1ns/1ps

module tb_m3_debug_rom;
    reg clk;
    reg reset_n;
    reg psel;
    reg penable;
    reg pwrite;
    reg [31:0] paddr;
    reg [3:0] pstrb;
    wire pready;
    wire [31:0] prdata;
    wire pslverr;
    reg [31:0] value;
    integer failures;

    m3_debug_rom dut (
        .clk(clk),
        .reset_n(reset_n),
        .psel(psel),
        .penable(penable),
        .pwrite(pwrite),
        .paddr(paddr),
        .pstrb(pstrb),
        .pready(pready),
        .prdata(prdata),
        .pslverr(pslverr)
    );

    always #5 clk = ~clk;

    task check_value;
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

    task apb_read;
        input [31:0] address;
        begin
            paddr = address;
            pwrite = 1'b0;
            pstrb = 4'b0;
            psel = 1'b1;
            penable = 1'b0;
            @(negedge clk);
            penable = 1'b1;
            while (!pready)
                @(negedge clk);
            if (!pready || pslverr) begin
                $display("FAIL: APB read failed at %08h", address);
                failures = failures + 1;
            end
            value = prdata;
            psel = 1'b0;
            penable = 1'b0;
            @(negedge clk);
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        psel = 1'b0;
        penable = 1'b0;
        pwrite = 1'b0;
        paddr = 32'b0;
        pstrb = 4'b0;
        failures = 0;
        repeat (2) @(negedge clk);
        reset_n = 1'b1;
        repeat (2) @(negedge clk);

        apb_read(32'hE00F_F000);
        check_value(32'hFFF0_F003, value, "ROM SCS entry");
        apb_read(32'hE00F_F004);
        check_value(32'hFFF0_2003, value, "ROM DWT entry");
        apb_read(32'hE00F_F008);
        check_value(32'hFFF0_3003, value, "ROM FPB entry");
        apb_read(32'hE00F_F00C);
        check_value(32'hFFF0_1002, value, "ROM ITM not-present entry");
        apb_read(32'hE00F_F010);
        check_value(32'hFFF4_1002, value, "ROM TPIU not-present entry");
        apb_read(32'hE00F_F014);
        check_value(32'hFFF4_2002, value, "ROM ETM not-present entry");
        apb_read(32'hE00F_F018);
        check_value(32'h0000_0000, value, "ROM end marker");
        apb_read(32'hE00F_FFCC);
        check_value(32'h0000_0001, value, "ROM MEMTYPE");
        apb_read(32'hE00F_FFF4);
        check_value(32'h0000_0010, value, "ROM CIDR class");

        apb_read(32'hE000_EFE4);
        check_value(32'h0000_00B0, value, "SCS PIDR1");
        apb_read(32'hE000_EFE8);
        check_value(32'h0000_000B, value, "SCS PIDR2");
        apb_read(32'hE000_EFF4);
        check_value(32'h0000_00E0, value, "SCS CIDR class");
        apb_read(32'hE000_1FE0);
        check_value(32'h0000_0002, value, "DWT PIDR0");
        apb_read(32'hE000_2FE0);
        check_value(32'h0000_0003, value, "FPB PIDR0");

        psel = 1'b1;
        penable = 1'b1;
        pwrite = 1'b1;
        paddr = 32'hE00F_F000;
        @(negedge clk);
        penable = 1'b1;
        while (!pready)
            @(negedge clk);
        check_value(32'h0000_0001, {31'b0, pslverr},
                    "ROM rejects writes");

        if (failures == 0)
            $display("PASS: m3_debug_rom");
        else
            $display("FAIL: m3_debug_rom (%0d failures)", failures);
        $finish;
    end
endmodule
