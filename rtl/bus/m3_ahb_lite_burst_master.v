`timescale 1ns/1ps

// AHB-Lite burst master for the educational cache-line burst contract.
//
// One CPU-side held command becomes one AHB-Lite INCR burst of one to four
// 32-bit beats. The transfer uses a simple non-pipelined address/data schedule
// so every address phase completes before the following data phase is driven.
// HWSTRB is the AMBA 5 AHB write-strobe extension and preserves the byte masks
// already produced by the core and caches.
module m3_ahb_lite_burst_master #(
    parameter [3:0] HPROT_VALUE = 4'b0011
) (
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

    output reg  [31:0]  m_ahb_haddr,
    output reg  [2:0]   m_ahb_hburst,
    output reg  [2:0]   m_ahb_hsize,
    output reg  [1:0]   m_ahb_htrans,
    output reg          m_ahb_hwrite,
    output reg  [3:0]   m_ahb_hprot,
    output reg  [31:0]  m_ahb_hwdata,
    output reg  [3:0]   m_ahb_hstrb,
    input  wire         m_ahb_hready,
    input  wire         m_ahb_hresp,
    input  wire [31:0]  m_ahb_hrdata
);
    localparam [1:0] AHB_IDLE  = 2'd0;
    localparam [1:0] AHB_ADDR  = 2'd1;
    localparam [1:0] AHB_DATA  = 2'd2;
    localparam [1:0] AHB_DONE  = 2'd3;

    localparam [1:0] AHB_IDLE_TRANSFER = 2'b00;
    localparam [1:0] AHB_NONSEQ        = 2'b10;
    localparam [1:0] AHB_SEQ           = 2'b11;

    localparam [2:0] AHB_INCR  = 3'b001;
    localparam [2:0] AHB_SIZE4 = 3'b010;

    reg [1:0]   state_q;
    reg [31:0]  command_addr_q;
    reg         command_we_q;
    reg [3:0]   command_len_q;
    reg [127:0] command_wdata_q;
    reg [15:0]  command_wstrb_q;

    reg [3:0]   address_beat_q;
    reg [3:0]   data_beat_q;
    reg [31:0]  read_word0_q;
    reg [31:0]  read_word1_q;
    reg [31:0]  read_word2_q;
    reg [31:0]  read_word3_q;

    reg         wait_for_req_low_q;
    reg [31:0]  selected_wdata;
    reg [3:0]   selected_wstrb;
    reg [127:0] completed_read_data;

    function [2:0] single_beat_hsize;
        input [3:0] strobe;
        begin
            if (strobe == 4'b1111)
                single_beat_hsize = 3'b010;
            else if ((strobe == 4'b0011) || (strobe == 4'b1100))
                single_beat_hsize = 3'b001;
            else
                single_beat_hsize = 3'b000;
        end
    endfunction

    always @* begin
        case (data_beat_q[1:0])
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
            4'd0: completed_read_data = {96'b0, m_ahb_hrdata};
            4'd1: completed_read_data =
                {64'b0, m_ahb_hrdata, read_word0_q};
            4'd2: completed_read_data =
                {32'b0, m_ahb_hrdata, read_word1_q, read_word0_q};
            default: completed_read_data =
                {m_ahb_hrdata, read_word2_q, read_word1_q, read_word0_q};
        endcase
    end

    always @* begin
        m_ahb_haddr  = command_addr_q +
                       {26'b0, address_beat_q, 2'b00};
        m_ahb_hburst = AHB_INCR;
        m_ahb_htrans = AHB_IDLE_TRANSFER;
        m_ahb_hwrite = command_we_q;
        m_ahb_hprot  = HPROT_VALUE;
        m_ahb_hwdata = selected_wdata;
        m_ahb_hstrb  = 4'b0000;
        m_ahb_hsize  = AHB_SIZE4;

        if ((command_len_q == 4'd0) && command_we_q)
            m_ahb_hsize = single_beat_hsize(command_wstrb_q[3:0]);

        if (state_q == AHB_ADDR) begin
            m_ahb_htrans =
                (address_beat_q == 4'd0) ? AHB_NONSEQ : AHB_SEQ;
            if (command_we_q)
                m_ahb_hstrb = selected_wstrb;
        end else if (state_q == AHB_DATA) begin
            if (command_we_q)
                m_ahb_hstrb = selected_wstrb;
        end
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state_q            <= AHB_IDLE;
            command_addr_q     <= 32'b0;
            command_we_q       <= 1'b0;
            command_len_q      <= 4'b0;
            command_wdata_q    <= 128'b0;
            command_wstrb_q    <= 16'b0;
            address_beat_q     <= 4'b0;
            data_beat_q        <= 4'b0;
            read_word0_q       <= 32'b0;
            read_word1_q       <= 32'b0;
            read_word2_q       <= 32'b0;
            read_word3_q       <= 32'b0;
            wait_for_req_low_q <= 1'b0;
            burst_rdata        <= 128'b0;
            burst_ready        <= 1'b0;
            burst_error        <= 1'b0;
        end else begin
            burst_ready <= 1'b0;
            burst_error <= 1'b0;

            case (state_q)
                AHB_IDLE: begin
                    if (wait_for_req_low_q) begin
                        if (!burst_req)
                            wait_for_req_low_q <= 1'b0;
                    end else if (burst_req) begin
                        if ((burst_len > 4'd3) ||
                            ((burst_len != 4'd0) &&
                             (burst_addr[1:0] != 2'b00))) begin
                            burst_error <= 1'b1;
                            wait_for_req_low_q <= 1'b1;
                        end else begin
                            command_addr_q  <= burst_addr;
                            command_we_q    <= burst_we;
                            command_len_q   <= burst_len;
                            command_wdata_q <= burst_wdata;
                            command_wstrb_q <= burst_wstrb;
                            address_beat_q  <= 4'b0;
                            data_beat_q     <= 4'b0;
                            read_word0_q    <= 32'b0;
                            read_word1_q    <= 32'b0;
                            read_word2_q    <= 32'b0;
                            read_word3_q    <= 32'b0;
                            state_q         <= AHB_ADDR;
                        end
                    end
                end

                AHB_ADDR: begin
                    if (m_ahb_hready) begin
                        data_beat_q <= address_beat_q;
                        state_q     <= AHB_DATA;
                    end
                end

                AHB_DATA: begin
                    if (m_ahb_hready) begin
                        if (m_ahb_hresp) begin
                            burst_error        <= 1'b1;
                            state_q            <= AHB_IDLE;
                            wait_for_req_low_q <= 1'b1;
                        end else begin
                            if (!command_we_q) begin
                                case (data_beat_q[1:0])
                                    2'd0: read_word0_q <= m_ahb_hrdata;
                                    2'd1: read_word1_q <= m_ahb_hrdata;
                                    2'd2: read_word2_q <= m_ahb_hrdata;
                                    default:
                                        read_word3_q <= m_ahb_hrdata;
                                endcase
                            end

                            if (data_beat_q == command_len_q) begin
                                if (!command_we_q)
                                    burst_rdata <= completed_read_data;
                                burst_ready <= 1'b1;
                                state_q <= AHB_IDLE;
                                wait_for_req_low_q <= 1'b1;
                            end else begin
                                data_beat_q    <= data_beat_q + 1'b1;
                                address_beat_q <= address_beat_q + 1'b1;
                                state_q        <= AHB_ADDR;
                            end
                        end
                    end
                end

                default: begin
                    state_q <= AHB_IDLE;
                end
            endcase
        end
    end
endmodule
