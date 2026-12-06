`timescale 1ns/1ps

// Held-burst to APB adapter for the non-cacheable peripheral aperture.
//
// The SoC cache contract permits up to four beats, but APB has no burst
// payload. The only legal mapping is therefore a single beat (`burst_len=0`).
// Longer requests fail without emitting an APB transfer. The request and all
// payload fields must remain stable until burst_ready or burst_error.
module m3_apb_burst_adapter (
    input  wire         clk,
    input  wire         reset_n,

    input  wire         burst_req,
    input  wire [31:0]  burst_addr,
    input  wire         burst_we,
    input  wire [3:0]   burst_len,
    input  wire [127:0] burst_wdata,
    input  wire [15:0]  burst_wstrb,
    output wire [127:0] burst_rdata,
    output wire         burst_ready,
    output wire         burst_error,

    output wire         m_apb_psel,
    output wire         m_apb_penable,
    output wire         m_apb_pwrite,
    output wire [31:0]  m_apb_paddr,
    output wire [31:0]  m_apb_pwdata,
    output wire [3:0]   m_apb_pstrb,
    input  wire         m_apb_pready,
    input  wire [31:0]  m_apb_prdata,
    input  wire         m_apb_pslverr
);
    wire single_beat_request = burst_req && (burst_len == 4'd0);
    wire bridge_ready;
    wire bridge_error;
    wire [31:0] bridge_rdata;

    m3_apb_bridge bridge (
        .clk(clk),
        .reset_n(reset_n),
        .cpu_req(single_beat_request),
        .cpu_addr(burst_addr),
        .cpu_we(burst_we),
        .cpu_wdata(burst_wdata[31:0]),
        .cpu_wstrb(burst_we ? burst_wstrb[3:0] : 4'b0000),
        .cpu_rdata(bridge_rdata),
        .cpu_ready(bridge_ready),
        .cpu_error(bridge_error),
        .m_apb_psel(m_apb_psel),
        .m_apb_penable(m_apb_penable),
        .m_apb_pwrite(m_apb_pwrite),
        .m_apb_paddr(m_apb_paddr),
        .m_apb_pwdata(m_apb_pwdata),
        .m_apb_pstrb(m_apb_pstrb),
        .m_apb_pready(m_apb_pready),
        .m_apb_prdata(m_apb_prdata),
        .m_apb_pslverr(m_apb_pslverr)
    );

    // The APB bridge captures PRDATA on the completion edge. Forward that
    // retained value: live PRDATA is no longer valid after PSEL deasserts,
    // while the burst requester may sample one cycle later.
    assign burst_rdata = {96'b0, bridge_rdata};
    assign burst_ready = burst_req && (burst_len == 4'd0) && bridge_ready;
    assign burst_error =
        (burst_req && (burst_len != 4'd0)) ||
        (burst_req && (burst_len == 4'd0) && bridge_error);
endmodule
