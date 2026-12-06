`timescale 1ns/1ps

// APB master bridge for the core's simple request/completion protocol.
//
// The request is held stable through APB SETUP and ACCESS. PSLVERR is returned
// as the core-side error indication.
module m3_apb_bridge (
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

    output reg         m_apb_psel,
    output reg         m_apb_penable,
    output reg         m_apb_pwrite,
    output reg  [31:0] m_apb_paddr,
    output reg  [31:0] m_apb_pwdata,
    output reg  [3:0]  m_apb_pstrb,
    input  wire        m_apb_pready,
    input  wire [31:0] m_apb_prdata,
    input  wire        m_apb_pslverr
);
    localparam APB_IDLE   = 1'b0;
    localparam APB_ACCESS = 1'b1;

    reg state_q;
    reg wait_for_req_low_q;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state_q       <= APB_IDLE;
            m_apb_psel    <= 1'b0;
            m_apb_penable <= 1'b0;
            m_apb_pwrite  <= 1'b0;
            m_apb_paddr   <= 32'b0;
            m_apb_pwdata  <= 32'b0;
            m_apb_pstrb   <= 4'b0;
            cpu_rdata     <= 32'b0;
            cpu_ready     <= 1'b0;
            cpu_error     <= 1'b0;
            wait_for_req_low_q <= 1'b0;
        end else begin
            cpu_ready <= 1'b0;
            cpu_error <= 1'b0;

            case (state_q)
                APB_IDLE: begin
                    m_apb_penable <= 1'b0;
                    if (wait_for_req_low_q) begin
                        if (!cpu_req)
                            wait_for_req_low_q <= 1'b0;
                    end else if (cpu_req) begin
                        m_apb_psel    <= 1'b1;
                        m_apb_pwrite  <= cpu_we;
                        m_apb_paddr   <= cpu_addr;
                        m_apb_pwdata  <= cpu_wdata;
                        m_apb_pstrb   <= cpu_we ? cpu_wstrb : 4'b0;
                        state_q       <= APB_ACCESS;
                    end else begin
                        m_apb_psel    <= 1'b0;
                        m_apb_pwrite  <= 1'b0;
                        m_apb_pstrb   <= 4'b0;
                    end
                end

                APB_ACCESS: begin
                    m_apb_penable <= 1'b1;
                    if (m_apb_pready) begin
                        cpu_rdata <= m_apb_prdata;
                        cpu_ready <= !m_apb_pslverr;
                        cpu_error <= m_apb_pslverr;
                        m_apb_psel <= 1'b0;
                        m_apb_penable <= 1'b0;
                        wait_for_req_low_q <= 1'b1;
                        state_q <= APB_IDLE;
                    end
                end

                default: state_q <= APB_IDLE;
            endcase
        end
    end
endmodule

