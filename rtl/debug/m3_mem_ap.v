`timescale 1ns/1ps

// Educational word-only MEM-AP with a 32-bit APB master.
//
// Register accesses use access_addr = A[3:2]:
//   0: CSW
//   1: TAR
//   3: DRW
//
// Reads produce a held response until access_response_ack is asserted. Writes
// are posted; an APB PSLVERR is reported as a one-cycle fault pulse so the DP
// can set STICKYERR. Only one APB transaction can be outstanding.
module m3_mem_ap #(
    parameter [31:0] AP_IDR_VALUE = 32'h2477_0011
) (
    input  wire        clk,
    input  wire        reset_n,

    // Access-port request. A request is issued as a one-cycle pulse.
    input  wire        access_req,
    input  wire        access_write,
    input  wire [3:0]  access_bank,
    input  wire [1:0]  access_addr,
    input  wire [31:0] access_wdata,
    output reg  [31:0] access_rdata,
    output reg         access_response_valid,
    output reg         access_error,
    output reg  [1:0]  access_response_addr,
    input  wire        access_response_ack,
    output reg         access_fault_pulse,
    output wire        access_busy,
    output reg  [31:0] csw_q,
    output reg  [31:0] tar_q,
    output wire [31:0] ap_idr,

    // APB master.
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
    localparam [1:0] APB_IDLE   = 2'b00;
    localparam [1:0] APB_SETUP  = 2'b01;
    localparam [1:0] APB_ACCESS = 2'b10;

    localparam [1:0] AP_CSW = 2'b00;
    localparam [1:0] AP_TAR = 2'b01;
    localparam [1:0] AP_DRW = 2'b11;
    localparam [3:0] AP_BANK0 = 4'd0;
    localparam [3:0] AP_BANK1 = 4'd1;

    reg [1:0] apb_state_q;
    reg       apb_write_q;
    reg       apb_banked_q;
    reg [1:0] apb_access_addr_q;
    wire [31:0] csw_read_value = {
        csw_q[31:8],
        access_busy,
        csw_q[6:0]
    };

    assign ap_idr = AP_IDR_VALUE;
    assign access_busy = (apb_state_q != APB_IDLE);

    // A successful increment wraps inside the current 4KB page. The size
    // field is constrained to word accesses, so the increment is always four.
    function [31:0] incremented_tar;
        input [31:0] address;
        begin
            if (address[11:0] == 12'hFFC)
                incremented_tar = {address[31:12], 12'b0};
            else
                incremented_tar = address + 32'd4;
        end
    endfunction

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            access_rdata          <= 32'b0;
            access_response_valid <= 1'b0;
            access_error          <= 1'b0;
            access_response_addr  <= 2'b0;
            access_fault_pulse    <= 1'b0;
            csw_q                 <= 32'h2000_0042;
            tar_q                 <= 32'b0;
            apb_state_q           <= APB_IDLE;
            apb_write_q           <= 1'b0;
            apb_banked_q          <= 1'b0;
            apb_access_addr_q     <= 2'b0;
            m_apb_psel            <= 1'b0;
            m_apb_penable         <= 1'b0;
            m_apb_pwrite          <= 1'b0;
            m_apb_paddr           <= 32'b0;
            m_apb_pwdata          <= 32'b0;
            m_apb_pstrb           <= 4'b0;
        end else begin
            access_fault_pulse <= 1'b0;

            if (access_response_ack)
                access_response_valid <= 1'b0;

            case (apb_state_q)
                APB_IDLE: begin
                    m_apb_psel    <= 1'b0;
                    m_apb_penable <= 1'b0;
                    m_apb_pwrite  <= 1'b0;
                    m_apb_pstrb   <= 4'b0;

                    if (access_req) begin
                        if (access_bank == AP_BANK1) begin
                            apb_write_q  <= access_write;
                            apb_banked_q <= 1'b1;
                            apb_access_addr_q <= access_addr;
                            m_apb_pwrite <= access_write;
                            m_apb_paddr  <=
                                {tar_q[31:4], access_addr, 2'b00};
                            m_apb_pwdata <= access_wdata;
                            m_apb_pstrb  <= access_write ? 4'hF : 4'b0;
                            m_apb_psel   <= 1'b1;
                            m_apb_penable <= 1'b0;
                            apb_state_q  <= APB_SETUP;
                        end else if (access_bank != AP_BANK0) begin
                            if (!access_write &&
                                !access_response_valid) begin
                                access_rdata          <= 32'b0;
                                access_error          <= 1'b1;
                                access_response_addr  <= access_addr;
                                access_response_valid <= 1'b1;
                            end else if (access_write) begin
                                access_fault_pulse <= 1'b1;
                            end
                        end else case (access_addr)
                            AP_CSW: begin
                                if (access_write) begin
                                    // SIZE is fixed at word and AddrInc is the
                                    // only useful mutable part of this subset.
                                    csw_q[5:4] <= access_wdata[5:4];
                                    csw_q[2:0] <= 3'b010;
                                    csw_q[29]  <= 1'b1;
                                end else if (!access_response_valid) begin
                                    access_rdata          <= csw_read_value;
                                    access_error          <= 1'b0;
                                    access_response_addr  <= AP_CSW;
                                    access_response_valid <= 1'b1;
                                end
                            end

                            AP_TAR: begin
                                if (access_write)
                                    tar_q <= access_wdata;
                                else if (!access_response_valid) begin
                                    access_rdata          <= tar_q;
                                    access_error          <= 1'b0;
                                    access_response_addr  <= AP_TAR;
                                    access_response_valid <= 1'b1;
                                end
                            end

                            AP_DRW: begin
                                apb_write_q   <= access_write;
                                apb_banked_q  <= 1'b0;
                                apb_access_addr_q <= AP_DRW;
                                m_apb_pwrite  <= access_write;
                                m_apb_paddr   <= tar_q;
                                m_apb_pwdata  <= access_wdata;
                                m_apb_pstrb   <= access_write ? 4'hF : 4'b0;
                                m_apb_psel    <= 1'b1;
                                m_apb_penable <= 1'b0;
                                apb_state_q   <= APB_SETUP;
                            end

                            default: begin
                                // Reserved AP bank-zero address.
                                if (!access_write &&
                                    !access_response_valid) begin
                                    access_rdata          <= 32'b0;
                                    access_error          <= 1'b1;
                                    access_response_addr  <= access_addr;
                                    access_response_valid <= 1'b1;
                                end else if (access_write) begin
                                    access_fault_pulse <= 1'b1;
                                end
                            end
                        endcase
                    end
                end

                APB_SETUP: begin
                    m_apb_psel    <= 1'b1;
                    m_apb_penable <= 1'b1;
                    apb_state_q   <= APB_ACCESS;
                end

                APB_ACCESS: begin
                    if (m_apb_pready) begin
                        m_apb_psel    <= 1'b0;
                        m_apb_penable <= 1'b0;
                        m_apb_pwrite  <= 1'b0;
                        m_apb_pstrb   <= 4'b0;
                        apb_state_q   <= APB_IDLE;

                        if (m_apb_pslverr) begin
                            if (apb_write_q)
                                access_fault_pulse <= 1'b1;
                            else begin
                                access_rdata          <= m_apb_prdata;
                                access_error          <= 1'b1;
                                access_response_addr  <= apb_access_addr_q;
                                access_response_valid <= 1'b1;
                            end
                        end else begin
                            if (!apb_write_q) begin
                                access_rdata          <= m_apb_prdata;
                                access_error          <= 1'b0;
                                access_response_addr  <= apb_access_addr_q;
                                access_response_valid <= 1'b1;
                            end

                            if (!apb_banked_q &&
                                (csw_q[5:4] != 2'b00))
                                tar_q <= incremented_tar(tar_q);
                        end
                    end
                end

                default: begin
                    apb_state_q   <= APB_IDLE;
                    m_apb_psel    <= 1'b0;
                    m_apb_penable <= 1'b0;
                end
            endcase
        end
    end
endmodule
