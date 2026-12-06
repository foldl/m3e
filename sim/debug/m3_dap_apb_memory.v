`timescale 1ns/1ps

// Small APB memory used by the DAP transport test. Addresses with upper nibble
// 4 return PSLVERR after the programmed wait states.
module m3_dap_apb_memory #(
    parameter integer WAIT_CYCLES = 3
) (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        psel,
    input  wire        penable,
    input  wire        pwrite,
    input  wire [31:0] paddr,
    input  wire [31:0] pwdata,
    input  wire [3:0]  pstrb,
    input  wire        stall,
    output wire        pready,
    output wire [31:0] prdata,
    output wire        pslverr,
    output reg         wait_seen,
    output reg         access_seen
);
    reg [31:0] memory_q [0:255];
    reg [7:0]  wait_count_q;
    integer index;

    wire access_active = psel && penable;
    wire access_error = (paddr[31:28] == 4'h4);
    wire response_ready =
        access_active && (wait_count_q >= WAIT_CYCLES) && !stall;

    assign pready = response_ready;
    assign pslverr = response_ready && access_error;
    assign prdata = memory_q[paddr[15:2]];

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            wait_count_q <= 8'b0;
            wait_seen <= 1'b0;
            access_seen <= 1'b0;
            for (index = 0; index < 256; index = index + 1)
                memory_q[index] <= 32'b0;
        end else begin
            if (!access_active) begin
                wait_count_q <= 8'b0;
            end else begin
                access_seen <= 1'b1;
                if (!response_ready) begin
                    wait_seen <= 1'b1;
                    if (wait_count_q != 8'hFF)
                        wait_count_q <= wait_count_q + 1'b1;
                end

                if (response_ready && !access_error && pwrite) begin
                    if (pstrb[0])
                        memory_q[paddr[15:2]][7:0] <= pwdata[7:0];
                    if (pstrb[1])
                        memory_q[paddr[15:2]][15:8] <= pwdata[15:8];
                    if (pstrb[2])
                        memory_q[paddr[15:2]][23:16] <= pwdata[23:16];
                    if (pstrb[3])
                        memory_q[paddr[15:2]][31:24] <= pwdata[31:24];
                end
            end
        end
    end
endmodule
