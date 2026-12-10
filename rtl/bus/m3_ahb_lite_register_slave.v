`timescale 1ns/1ps

// AHB-Lite register slave for one-word peripheral accesses.
//
// The peripheral side uses the project's held request/completion contract.
// NONSEQ and SEQ address phases are accepted, but each beat must be one aligned
// 32-bit transfer. HWSTRB is forwarded so register byte writes retain their
// existing semantics.
module m3_ahb_lite_register_slave (
    input  wire        clk,
    input  wire        reset_n,

    input  wire [31:0] s_ahb_haddr,
    input  wire [2:0]  s_ahb_hsize,
    input  wire [1:0]  s_ahb_htrans,
    input  wire        s_ahb_hwrite,
    input  wire [3:0]  s_ahb_hprot,
    input  wire [31:0] s_ahb_hwdata,
    input  wire [3:0]  s_ahb_hstrb,
    input  wire        s_ahb_hready,
    output wire        s_ahb_hreadyout,
    output wire        s_ahb_hresp,
    output wire [31:0] s_ahb_hrdata,

    output wire        reg_req,
    output wire        reg_we,
    output wire [31:0] reg_addr,
    output wire [31:0] reg_wdata,
    output wire [3:0]  reg_wstrb,
    input  wire [31:0] reg_rdata,
    input  wire        reg_ready,
    input  wire        reg_error
);
    localparam AHB_IDLE     = 1'b0;
    localparam AHB_RESPONSE = 1'b1;

    wire htrans_valid = s_ahb_htrans[1];

    reg        state_q;
    reg [31:0] address_q;
    reg        write_q;
    reg        protocol_error_q;

    wire address_accept =
        (state_q == AHB_IDLE) && s_ahb_hready && htrans_valid;
    wire protocol_error =
        (s_ahb_hsize != 3'b010) || (s_ahb_haddr[1:0] != 2'b00);
    wire response_valid =
        (state_q == AHB_RESPONSE) &&
        (protocol_error_q || reg_ready || reg_error);

    assign s_ahb_hreadyout =
        (state_q == AHB_IDLE) ? 1'b1 : response_valid;
    assign s_ahb_hresp =
        (state_q == AHB_RESPONSE) &&
        (protocol_error_q || reg_error);
    assign s_ahb_hrdata =
        (state_q == AHB_RESPONSE) ? reg_rdata : 32'b0;

    assign reg_req =
        (state_q == AHB_RESPONSE) && !protocol_error_q;
    assign reg_we    = write_q;
    assign reg_addr  = address_q;
    assign reg_wdata = s_ahb_hwdata;
    assign reg_wstrb = write_q ? s_ahb_hstrb : 4'b0000;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state_q          <= AHB_IDLE;
            address_q        <= 32'b0;
            write_q          <= 1'b0;
            protocol_error_q <= 1'b0;
        end else begin
            case (state_q)
                AHB_IDLE: begin
                    if (address_accept) begin
                        address_q        <= s_ahb_haddr;
                        write_q          <= s_ahb_hwrite;
                        protocol_error_q <= protocol_error;
                        state_q          <= AHB_RESPONSE;
                    end
                end

                AHB_RESPONSE: begin
                    if (response_valid)
                        state_q <= AHB_IDLE;
                end

                default: state_q <= AHB_IDLE;
            endcase
        end
    end
endmodule
