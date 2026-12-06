`timescale 1ns/1ps

// AXI4-Lite master adapter for the core's simple request/completion protocol.
//
// The adapter keeps one request outstanding. AW and W are independent AXI
// channels, so both VALID signals are held until their respective handshakes.
// B completes a write and R completes a read.
module m3_axi4lite_master (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        cpu_req,
    input  wire [31:0] cpu_addr,
    input  wire        cpu_we,
    input  wire [31:0] cpu_wdata,
    input  wire [3:0]  cpu_wstrb,
    output reg  [31:0] cpu_rdata,
    output reg         cpu_ready,
    output reg         cpu_error,

    output wire [31:0] m_axi_awaddr,
    output wire [2:0]  m_axi_awprot,
    output wire        m_axi_awvalid,
    input  wire        m_axi_awready,
    output wire [31:0] m_axi_wdata,
    output wire [3:0]  m_axi_wstrb,
    output wire        m_axi_wvalid,
    input  wire        m_axi_wready,
    input  wire [1:0]  m_axi_bresp,
    input  wire        m_axi_bvalid,
    output wire        m_axi_bready,

    output wire [31:0] m_axi_araddr,
    output wire [2:0]  m_axi_arprot,
    output wire        m_axi_arvalid,
    input  wire        m_axi_arready,
    input  wire [31:0] m_axi_rdata,
    input  wire [1:0]  m_axi_rresp,
    input  wire        m_axi_rvalid,
    output wire        m_axi_rready
);
    localparam [1:0] AXI_IDLE       = 2'd0;
    localparam [1:0] AXI_WRITE_WAIT = 2'd1;
    localparam [1:0] AXI_READ_WAIT  = 2'd2;

    reg [1:0]  state_q;
    reg [31:0] request_addr_q;
    reg        request_we_q;
    reg [31:0] request_wdata_q;
    reg [3:0]  request_wstrb_q;
    reg        aw_done_q;
    reg        w_done_q;
    reg        ar_done_q;
    reg        wait_for_req_low_q;

    assign m_axi_awaddr = request_addr_q;
    assign m_axi_awprot = 3'b000;
    assign m_axi_awvalid = (state_q == AXI_WRITE_WAIT) && !aw_done_q;
    assign m_axi_wdata = request_wdata_q;
    assign m_axi_wstrb = request_wstrb_q;
    assign m_axi_wvalid = (state_q == AXI_WRITE_WAIT) && !w_done_q;
    assign m_axi_bready = (state_q == AXI_WRITE_WAIT);
    assign m_axi_araddr = request_addr_q;
    assign m_axi_arprot = 3'b000;
    assign m_axi_arvalid =
        (state_q == AXI_READ_WAIT) && !ar_done_q;
    assign m_axi_rready = (state_q == AXI_READ_WAIT);

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state_q        <= AXI_IDLE;
            request_addr_q <= 32'b0;
            request_we_q   <= 1'b0;
            request_wdata_q <= 32'b0;
            request_wstrb_q <= 4'b0;
            aw_done_q      <= 1'b0;
            w_done_q       <= 1'b0;
            ar_done_q      <= 1'b0;
            wait_for_req_low_q <= 1'b0;
            cpu_rdata      <= 32'b0;
            cpu_ready      <= 1'b0;
            cpu_error      <= 1'b0;
        end else begin
            cpu_ready <= 1'b0;
            cpu_error <= 1'b0;

            case (state_q)
                AXI_IDLE: begin
                    aw_done_q <= 1'b0;
                    w_done_q  <= 1'b0;
                    ar_done_q <= 1'b0;
                    if (wait_for_req_low_q) begin
                        if (!cpu_req)
                            wait_for_req_low_q <= 1'b0;
                    end else if (cpu_req) begin
                        request_addr_q  <= cpu_addr;
                        request_we_q    <= cpu_we;
                        request_wdata_q <= cpu_wdata;
                        request_wstrb_q <= cpu_wstrb;
                        state_q <= cpu_we ? AXI_WRITE_WAIT : AXI_READ_WAIT;
                    end
                end

                AXI_WRITE_WAIT: begin
                    if (m_axi_awvalid && m_axi_awready)
                        aw_done_q <= 1'b1;
                    if (m_axi_wvalid && m_axi_wready)
                        w_done_q <= 1'b1;
                    if (m_axi_bvalid) begin
                        cpu_ready <= (m_axi_bresp == 2'b00);
                        cpu_error <= (m_axi_bresp != 2'b00);
                        wait_for_req_low_q <= 1'b1;
                        state_q   <= AXI_IDLE;
                    end
                end

                AXI_READ_WAIT: begin
                    if (m_axi_arvalid && m_axi_arready)
                        ar_done_q <= 1'b1;
                    if (m_axi_rvalid) begin
                        cpu_rdata <= m_axi_rdata;
                        cpu_ready <= (m_axi_rresp == 2'b00);
                        cpu_error <= (m_axi_rresp != 2'b00);
                        wait_for_req_low_q <= 1'b1;
                        state_q   <= AXI_IDLE;
                    end
                end

                default: state_q <= AXI_IDLE;
            endcase
        end
    end
endmodule

