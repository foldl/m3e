`timescale 1ns/1ps

module tb_m3_flash_cacheability_gate;
    reg        requested;
    reg [31:0] address;
    wire       cacheable;

    m3_flash_cacheability_gate dut (
        .requested(requested),
        .address(address),
        .cacheable(cacheable)
    );

    initial begin
        requested = 1'b0;
        address = 32'h0001_0000;
        #1;
        if (cacheable !== 1'b0)
            $fatal(1, "cacheability gate ignored requested=0");

        requested = 1'b1;
        address = 32'h0000_0000;
        #1;
        if (cacheable !== 1'b0)
            $fatal(1, "boot RAM was incorrectly cacheable");

        address = 32'h2000_0000;
        #1;
        if (cacheable !== 1'b0)
            $fatal(1, "system RAM was incorrectly cacheable");

        address = 32'h0001_0000;
        #1;
        if (cacheable !== 1'b1)
            $fatal(1, "flash window start was not cacheable");

        address = 32'h0080_FFFF;
        #1;
        if (cacheable !== 1'b1)
            $fatal(1, "flash window end-1 was not cacheable");

        address = 32'h0081_0000;
        #1;
        if (cacheable !== 1'b0)
            $fatal(1, "address beyond flash window was cacheable");

        $display("PASS: flash-only instruction cacheability");
        $finish;
    end
endmodule
