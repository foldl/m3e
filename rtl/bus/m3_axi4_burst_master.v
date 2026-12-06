`timescale 1ns/1ps

// AXI4 INCR-burst master for the educational cache-line burst contract.
//
// One CPU-side command is converted into one AXI4 transaction. The legal
// payload covers one to four 32-bit beats, so burst_len is constrained to the
// AXI encoding values 0 through 3. AW/W and AR/R handshakes may occur in
// different cycles; all command payload is held until completion.
module m3_axi4_burst_master (
    input  wire         clk,
    input  wire         reset_n,

    input  wire         burst_req,
    input  wire [31:0]  burst_addr,
    input  wire         burst_we,
    input  wire [3:0]   burst_len,
    input  wire [127:0] burst_wdata,
    input  wire [15:0]  burst_wstrb,
    output reg  [127:0] burst_rdata,
    output reg          burst_ready,
    output reg          burst_error,

    output wire [0:0]   m_axi_awid,
    output wire [31:0]  m_axi_awaddr,
    output wire [3:0]   m_axi_awlen,
    output wire [2:0]   m_axi_awsize,
    output wire [1:0]   m_axi_awburst,
    output wire [2:0]   m_axi_awprot,
    output wire         m_axi_awvalid,
    input  wire         m_axi_awready,
    output wire [31:0]  m_axi_wdata,
    output wire [3:0]   m_axi_wstrb,
    output wire         m_axi_wlast,
    output wire         m_axi_wvalid,
    input  wire         m_axi_wready,
    input  wire [0:0]   m_axi_bid,
    input  wire [1:0]   m_axi_bresp,
    input  wire         m_axi_bvalid,
    output wire         m_axi_bready,

    output wire [0:0]   m_axi_arid,
    output wire [31:0]  m_axi_araddr,
    output wire [3:0]   m_axi_arlen,
    output wire [2:0]   m_axi_arsize,
    output wire [1:0]   m_axi_arburst,
    output wire [2:0]   m_axi_arprot,
    output wire         m_axi_arvalid,
    input  wire         m_axi_arready,
    input  wire [0:0]   m_axi_rid,
    input  wire [31:0]  m_axi_rdata,
    input  wire [1:0]   m_axi_rresp,
    input  wire         m_axi_rlast,
    input  wire         m_axi_rvalid,
    output wire         m_axi_rready
);
    localparam [1:0] AXI_IDLE  = 2'd0;
    localparam [1:0] AXI_WRITE = 2'd1;
    localparam [1:0] AXI_READ  = 2'd2;

    localparam [1:0] AXI_OKAY  = 2'b00;
    localparam [1:0] AXI_INCR  = 2'b01;
    localparam [2:0] AXI_SIZE4 = 3'b010;

    reg [1:0]   state_q;
    reg [31:0]  command_addr_q;
    reg         command_we_q;
    reg [3:0]   command_len_q;
    reg [127:0] command_wdata_q;
    reg [15:0]  command_wstrb_q;

    reg         aw_done_q;
    reg         w_done_q;
    reg [3:0]   write_beat_q;

    reg         ar_done_q;
    reg [3:0]   read_beat_q;
    reg [31:0] read_word0_q;
    reg [31:0] read_word1_q;
    reg [31:0] read_word2_q;
    reg [31:0] read_word3_q;
    reg         read_error_q;

    // A completed command is not accepted again until the requester observes
    // the completion pulse and releases burst_req.
    reg         wait_for_req_low_q;

    reg [31:0] selected_wdata;
    reg [3:0]  selected_wstrb;
    reg [127:0] completed_read_data;

    assign m_axi_awid    = 1'b0;
    assign m_axi_awaddr  = command_addr_q;
    assign m_axi_awlen   = command_len_q;
    assign m_axi_awsize  = AXI_SIZE4;
    assign m_axi_awburst = AXI_INCR;
    assign m_axi_awprot  = 3'b000;
    assign m_axi_awvalid = (state_q == AXI_WRITE) && !aw_done_q;

    assign m_axi_wdata   = selected_wdata;
    assign m_axi_wstrb   = selected_wstrb;
    assign m_axi_wlast   =
        (state_q == AXI_WRITE) && !w_done_q &&
        (write_beat_q == command_len_q);
    assign m_axi_wvalid  = (state_q == AXI_WRITE) && !w_done_q;
    assign m_axi_bready  = (state_q == AXI_WRITE);

    assign m_axi_arid    = 1'b0;
    assign m_axi_araddr  = command_addr_q;
    assign m_axi_arlen   = command_len_q;
    assign m_axi_arsize  = AXI_SIZE4;
    assign m_axi_arburst = AXI_INCR;
    assign m_axi_arprot  = 3'b000;
    assign m_axi_arvalid = (state_q == AXI_READ) && !ar_done_q;
    assign m_axi_rready  = (state_q == AXI_READ);

    always @* begin
        case (write_beat_q[1:0])
            2'd0: begin
                selected_wdata = command_wdata_q[31:0];
                selected_wstrb = command_wstrb_q[3:0];
            end
            2'd1: begin
                selected_wdata = command_wdata_q[63:32];
                selected_wstrb = command_wstrb_q[7:4];
            end
            2'd2: begin
                selected_wdata = command_wdata_q[95:64];
                selected_wstrb = command_wstrb_q[11:8];
            end
            default: begin
                selected_wdata = command_wdata_q[127:96];
                selected_wstrb = command_wstrb_q[15:12];
            end
        endcase
    end

    always @* begin
        completed_read_data = 128'b0;
        case (command_len_q)
            4'd0: completed_read_data = {96'b0, m_axi_rdata};
            4'd1: completed_read_data =
                {64'b0, m_axi_rdata, read_word0_q};
            4'd2: completed_read_data =
                {32'b0, m_axi_rdata,
                 read_word1_q, read_word0_q};
            default: completed_read_data =
                {m_axi_rdata, read_word2_q,
                 read_word1_q, read_word0_q};
        endcase
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state_q           <= AXI_IDLE;
            command_addr_q    <= 32'b0;
            command_we_q      <= 1'b0;
            command_len_q     <= 4'b0;
            command_wdata_q   <= 128'b0;
            command_wstrb_q   <= 16'b0;
            aw_done_q         <= 1'b0;
            w_done_q          <= 1'b0;
            write_beat_q      <= 4'b0;
            ar_done_q         <= 1'b0;
            read_beat_q       <= 4'b0;
            read_word0_q      <= 32'b0;
            read_word1_q      <= 32'b0;
            read_word2_q      <= 32'b0;
            read_word3_q      <= 32'b0;
            read_error_q      <= 1'b0;
            wait_for_req_low_q <= 1'b0;
            burst_rdata       <= 128'b0;
            burst_ready       <= 1'b0;
            burst_error       <= 1'b0;
        end else begin
            burst_ready <= 1'b0;
            burst_error <= 1'b0;

            case (state_q)
                AXI_IDLE: begin
                    if (wait_for_req_low_q) begin
                        if (!burst_req)
                            wait_for_req_low_q <= 1'b0;
                    end else if (burst_req) begin
                        if ((burst_len > 4'd3) ||
                            (burst_addr[1:0] != 2'b00)) begin
                            // The packed 128-bit payload and 32-bit AXI data
                            // lanes define this educational legal subset.
                            burst_error <= 1'b1;
                            wait_for_req_low_q <= 1'b1;
                        end else begin
                            command_addr_q  <= burst_addr;
                            command_we_q    <= burst_we;
                            command_len_q   <= burst_len;
                            command_wdata_q <= burst_wdata;
                            command_wstrb_q <= burst_wstrb;
                            aw_done_q       <= 1'b0;
                            w_done_q        <= 1'b0;
                            write_beat_q    <= 4'b0;
                            ar_done_q       <= 1'b0;
                            read_beat_q     <= 4'b0;
                            read_word0_q <= 32'b0;
                            read_word1_q <= 32'b0;
                            read_word2_q <= 32'b0;
                            read_word3_q <= 32'b0;
                            read_error_q    <= 1'b0;
                            state_q <= burst_we ? AXI_WRITE : AXI_READ;
                        end
                    end
                end

                AXI_WRITE: begin
                    if (m_axi_awvalid && m_axi_awready)
                        aw_done_q <= 1'b1;

                    if (m_axi_wvalid && m_axi_wready) begin
                        if (m_axi_wlast)
                            w_done_q <= 1'b1;
                        else
                            write_beat_q <= write_beat_q + 1'b1;
                    end

                    if (aw_done_q && w_done_q && m_axi_bvalid) begin
                        burst_ready <=
                            (m_axi_bresp == AXI_OKAY) &&
                            (m_axi_bid == 1'b0);
                        burst_error <=
                            (m_axi_bresp != AXI_OKAY) ||
                            (m_axi_bid != 1'b0);
                        state_q <= AXI_IDLE;
                        wait_for_req_low_q <= 1'b1;
                    end
                end

                AXI_READ: begin
                    if (m_axi_arvalid && m_axi_arready)
                        ar_done_q <= 1'b1;

                    if (ar_done_q && m_axi_rvalid && m_axi_rready) begin
                        if (read_beat_q == command_len_q) begin
                            burst_rdata <= completed_read_data;
                            burst_ready <=
                                !read_error_q &&
                                (m_axi_rresp == AXI_OKAY) &&
                                (m_axi_rid == 1'b0) &&
                                m_axi_rlast;
                            burst_error <=
                                read_error_q ||
                                (m_axi_rresp != AXI_OKAY) ||
                                (m_axi_rid != 1'b0) ||
                                !m_axi_rlast;
                            ar_done_q <= 1'b0;
                            read_beat_q <= 4'b0;
                            state_q <= AXI_IDLE;
                            wait_for_req_low_q <= 1'b1;
                        end else begin
                            case (read_beat_q[1:0])
                                2'd0: read_word0_q <= m_axi_rdata;
                                2'd1: read_word1_q <= m_axi_rdata;
                                2'd2: read_word2_q <= m_axi_rdata;
                                default:
                                    read_word3_q <= m_axi_rdata;
                            endcase
                            read_beat_q <= read_beat_q + 1'b1;
                        end

                        // An early RLAST, a non-OKAY beat, or a final RRESP
                        // error makes the whole burst fail. Remaining beats
                        // are still drained so the AXI read channel returns to
                        // a well-defined idle state.
                        read_error_q <=
                            read_error_q ||
                            (m_axi_rresp != AXI_OKAY) ||
                            (m_axi_rid != 1'b0) ||
                            (m_axi_rlast !=
                             (read_beat_q == command_len_q));
                    end
                end

                default: state_q <= AXI_IDLE;
            endcase
        end
    end
endmodule
