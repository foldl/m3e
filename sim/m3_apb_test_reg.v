`timescale 1ns/1ps

// One-register APB peripheral used by the cache/APB integration test.
module m3_apb_test_reg (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        psel,
    input  wire        penable,
    input  wire        pwrite,
    input  wire [31:0] paddr,
    input  wire [31:0] pwdata,
    input  wire [3:0]  pstrb,
    output wire        pready,
    output reg  [31:0] prdata,
    output wire        pslverr
);
    reg [31:0] value_q;

    assign pready = psel && penable;
    assign pslverr = 1'b0;

    always @* begin
        prdata = value_q;
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            value_q <= 32'b0;
        else if (psel && penable && pwrite) begin
            if (pstrb[0]) value_q[7:0] <= pwdata[7:0];
            if (pstrb[1]) value_q[15:8] <= pwdata[15:8];
            if (pstrb[2]) value_q[23:16] <= pwdata[23:16];
            if (pstrb[3]) value_q[31:24] <= pwdata[31:24];
        end
    end
endmodule

