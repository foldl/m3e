`timescale 1ns/1ps

// Full AXI4 slave adapter for one-beat peripheral register accesses.
//
// The peripheral side uses the project's held request/completion contract.
// This module deliberately supports one outstanding transaction. AW and W may
// arrive in different cycles, but their payloads are captured independently.
module m3_axi4_register_slave (
    input  wire        clk,
    input  wire        reset_n,

    input  wire [0:0]  s_axi_awid,
    input  wire [31:0] s_axi_awaddr,
    input  wire [3:0]  s_axi_awlen,
    input  wire [2:0]  s_axi_awsize,
    input  wire [1:0]  s_axi_awburst,
    input  wire [2:0]  s_axi_awprot,
    input  wire        s_axi_awvalid,
    output wire        s_axi_awready,
    input  wire [31:0] s_axi_wdata,
    input  wire [3:0]  s_axi_wstrb,
    input  wire        s_axi_wlast,
    input  wire        s_axi_wvalid,
    output wire        s_axi_wready,
    output wire [0:0]  s_axi_bid,
    output wire [1:0]  s_axi_bresp,
    output wire        s_axi_bvalid,
    input  wire        s_axi_bready,

    input  wire [0:0]  s_axi_arid,
    input  wire [31:0] s_axi_araddr,
    input  wire [3:0]  s_axi_arlen,
    input  wire [2:0]  s_axi_arsize,
    input  wire [1:0]  s_axi_arburst,
    input  wire [2:0]  s_axi_arprot,
    input  wire        s_axi_arvalid,
    output wire        s_axi_arready,
    output wire [0:0]  s_axi_rid,
    output wire [31:0] s_axi_rdata,
    output wire [1:0]  s_axi_rresp,
    output wire        s_axi_rlast,
    output wire        s_axi_rvalid,
    input  wire        s_axi_rready,

    output wire        reg_req,
    output reg         reg_we,
    output reg  [31:0] reg_addr,
    output reg  [31:0] reg_wdata,
    output reg  [3:0]  reg_wstrb,
    input  wire [31:0] reg_rdata,
    input  wire        reg_ready,
    input  wire        reg_error
);
    localparam [2:0] AXI_IDLE           = 3'd0;
    localparam [2:0] AXI_WRITE_REQUEST  = 3'd1;
    localparam [2:0] AXI_WRITE_RESPONSE = 3'd2;
    localparam [2:0] AXI_READ_REQUEST   = 3'd3;
    localparam [2:0] AXI_READ_RESPONSE  = 3'd4;

    localparam [1:0] AXI_OKAY   = 2'b00;
    localparam [1:0] AXI_SLVERR = 2'b10;

    reg [2:0] state_q;

    reg        aw_done_q;
    reg [0:0]  awid_q;
    reg [31:0] awaddr_q;
    reg [3:0]  awlen_q;
    reg [2:0]  awsize_q;
    reg [1:0]  awburst_q;
    reg        aw_error_q;

    reg        w_done_q;
    reg [31:0] wdata_q;
    reg [3:0]  wstrb_q;
    reg        wlast_q;

    reg        response_error_q;
    reg [31:0] read_data_q;

    wire write_selected =
        aw_done_q || w_done_q || s_axi_awvalid || s_axi_wvalid;
    wire aw_take = s_axi_awvalid && s_axi_awready;
    wire w_take  = s_axi_wvalid && s_axi_wready;
    wire write_parts_ready =
        (aw_done_q || aw_take) && (w_done_q || w_take);
    wire ar_take =
        s_axi_arvalid && s_axi_arready &&
        !write_selected && !write_parts_ready;
    wire current_aw_error =
        (s_axi_awid != 1'b0) ||
        (s_axi_awlen != 4'd0) ||
        (s_axi_awsize != 3'b010) ||
        (s_axi_awburst != 2'b01) ||
        (s_axi_awaddr[1:0] != 2'b00);
    wire selected_aw_error = aw_done_q ? aw_error_q : current_aw_error;
    wire selected_wlast   = w_done_q ? wlast_q : s_axi_wlast;
    wire write_protocol_error =
        selected_aw_error || !selected_wlast;
    wire read_protocol_error =
        (s_axi_arid != 1'b0) ||
        (s_axi_arlen != 4'd0) ||
        (s_axi_arsize != 3'b010) ||
        (s_axi_arburst != 2'b01) ||
        (s_axi_araddr[1:0] != 2'b00);

    assign s_axi_awready = (state_q == AXI_IDLE) && !aw_done_q;
    assign s_axi_wready  = (state_q == AXI_IDLE) && !w_done_q;
    assign s_axi_arready = (state_q == AXI_IDLE) && !write_selected;

    assign s_axi_bid    = awid_q;
    assign s_axi_bresp  = response_error_q ? AXI_SLVERR : AXI_OKAY;
    assign s_axi_bvalid = (state_q == AXI_WRITE_RESPONSE);

    assign s_axi_rid    = 1'b0;
    assign s_axi_rdata  = read_data_q;
    assign s_axi_rresp  = response_error_q ? AXI_SLVERR : AXI_OKAY;
    assign s_axi_rlast  = 1'b1;
    assign s_axi_rvalid = (state_q == AXI_READ_RESPONSE);
    assign reg_req =
        (state_q == AXI_WRITE_REQUEST) ||
        (state_q == AXI_READ_REQUEST);

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state_q          <= AXI_IDLE;
            aw_done_q        <= 1'b0;
            awid_q           <= 1'b0;
            awaddr_q         <= 32'b0;
            awlen_q          <= 4'b0;
            awsize_q         <= 3'b0;
            awburst_q        <= 2'b0;
            aw_error_q       <= 1'b0;
            w_done_q         <= 1'b0;
            wdata_q          <= 32'b0;
            wstrb_q          <= 4'b0;
            wlast_q          <= 1'b0;
            response_error_q <= 1'b0;
            read_data_q      <= 32'b0;
            reg_we           <= 1'b0;
            reg_addr         <= 32'b0;
            reg_wdata        <= 32'b0;
            reg_wstrb        <= 4'b0;
        end else begin
            case (state_q)
                AXI_IDLE: begin
                    if (aw_take) begin
                        aw_done_q  <= 1'b1;
                        awid_q     <= s_axi_awid;
                        awaddr_q   <= s_axi_awaddr;
                        awlen_q    <= s_axi_awlen;
                        awsize_q   <= s_axi_awsize;
                        awburst_q  <= s_axi_awburst;
                        aw_error_q <= current_aw_error;
                    end

                    if (w_take) begin
                        w_done_q <= 1'b1;
                        wdata_q  <= s_axi_wdata;
                        wstrb_q  <= s_axi_wstrb;
                        wlast_q  <= s_axi_wlast;
                    end

                    if (ar_take) begin
                        if (read_protocol_error) begin
                            response_error_q <= 1'b1;
                            state_q <= AXI_READ_RESPONSE;
                        end else begin
                            reg_we           <= 1'b0;
                            reg_addr         <= s_axi_araddr;
                            reg_wdata        <= 32'b0;
                            reg_wstrb        <= 4'b0;
                            response_error_q <= 1'b0;
                            state_q <= AXI_READ_REQUEST;
                        end
                    end else if (write_parts_ready) begin
                        if (write_protocol_error) begin
                            response_error_q <= 1'b1;
                            state_q <= AXI_WRITE_RESPONSE;
                        end else begin
                            reg_we    <= 1'b1;
                            reg_addr  <= aw_done_q ? awaddr_q : s_axi_awaddr;
                            reg_wdata <= w_done_q ? wdata_q : s_axi_wdata;
                            reg_wstrb <= w_done_q ? wstrb_q : s_axi_wstrb;
                            response_error_q <= 1'b0;
                            state_q <= AXI_WRITE_REQUEST;
                        end
                    end
                end

                AXI_WRITE_REQUEST: begin
                    if (reg_ready || reg_error) begin
                        response_error_q <= response_error_q || reg_error;
                        state_q <= AXI_WRITE_RESPONSE;
                    end
                end

                AXI_WRITE_RESPONSE: begin
                    if (s_axi_bready) begin
                        aw_done_q <= 1'b0;
                        w_done_q  <= 1'b0;
                        state_q   <= AXI_IDLE;
                    end
                end

                AXI_READ_REQUEST: begin
                    if (reg_ready || reg_error) begin
                        read_data_q     <= reg_rdata;
                        response_error_q <= response_error_q || reg_error;
                        state_q <= AXI_READ_RESPONSE;
                    end
                end

                AXI_READ_RESPONSE: begin
                    if (s_axi_rready)
                        state_q <= AXI_IDLE;
                end

                default: state_q <= AXI_IDLE;
            endcase
        end
    end
endmodule
