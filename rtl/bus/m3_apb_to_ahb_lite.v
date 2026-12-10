`timescale 1ns/1ps

// Single-transaction APB slave to AHB-Lite master bridge.
//
// This is used by the debug MEM-AP to reach the same AHB-Lite system fabric as
// the processor. It performs one non-sequential word transfer at a time and
// holds APB PREADY low until the AHB data phase completes.
module m3_apb_to_ahb_lite (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        psel,
    input  wire        penable,
    input  wire        pwrite,
    input  wire [31:0] paddr,
    input  wire [31:0] pwdata,
    input  wire [3:0]  pstrb,
    output reg         pready,
    output reg  [31:0] prdata,
    output reg         pslverr,

    output wire [31:0] m_ahb_haddr,
    output wire [2:0]  m_ahb_hburst,
    output wire [2:0]  m_ahb_hsize,
    output wire [1:0]  m_ahb_htrans,
    output wire        m_ahb_hwrite,
    output wire [3:0]  m_ahb_hprot,
    output wire [31:0] m_ahb_hwdata,
    output wire [3:0]  m_ahb_hstrb,
    output wire        m_ahb_data_phase,
    input  wire        m_ahb_hready,
    input  wire        m_ahb_hresp,
    input  wire [31:0] m_ahb_hrdata
);
    localparam [1:0] IDLE  = 2'd0;
    localparam [1:0] ADDR  = 2'd1;
    localparam [1:0] DATA  = 2'd2;
    localparam [1:0] DONE  = 2'd3;

    reg [1:0]  state_q;
    reg [31:0] addr_q;
    reg [31:0] wdata_q;
    reg [3:0]  strb_q;
    reg        write_q;

    assign m_ahb_haddr  = addr_q;
    assign m_ahb_hburst = 3'b000;
    assign m_ahb_hsize  = 3'b010;
    assign m_ahb_htrans = (state_q == ADDR) ? 2'b10 : 2'b00;
    assign m_ahb_hwrite = write_q;
    assign m_ahb_hprot  = 4'b0011;
    assign m_ahb_hwdata = wdata_q;
    assign m_ahb_hstrb  = write_q ? strb_q : 4'b0000;
    assign m_ahb_data_phase = (state_q == DATA);

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state_q <= IDLE;
            addr_q  <= 32'b0;
            wdata_q <= 32'b0;
            strb_q  <= 4'b0;
            write_q <= 1'b0;
            pready  <= 1'b0;
            prdata  <= 32'b0;
            pslverr <= 1'b0;
        end else begin
            pready  <= 1'b0;
            pslverr <= 1'b0;

            case (state_q)
                IDLE: begin
                    if (psel && penable) begin
                        addr_q  <= paddr;
                        wdata_q <= pwdata;
                        strb_q  <= pstrb;
                        write_q <= pwrite;
                        state_q <= ADDR;
                    end
                end

                ADDR: begin
                    if (m_ahb_hready) begin
                        state_q <= DATA;
                    end
                end

                DATA: begin
                    if (m_ahb_hready) begin
                        prdata  <= m_ahb_hrdata;
                        pslverr <= m_ahb_hresp;
                        pready  <= 1'b1;
                        state_q <= DONE;
                    end
                end

                DONE: begin
                    state_q <= IDLE;
                end

                default: state_q <= IDLE;
            endcase
        end
    end
endmodule
