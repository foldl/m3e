`timescale 1ns/1ps

// Single outstanding data transaction controller.
//
// The controller converts a byte, halfword, or word access into stable bus
// write strobes and holds the transaction until the memory responds. It
// performs one transaction per request; the core decides whether an unaligned
// access can be completed or must fault.
module m3_bus_controller (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        start,
    input  wire [31:0] address,
    input  wire        write_enable,
    input  wire [31:0] write_data,
    input  wire [1:0]  access_size,

    output wire        busy,
    output reg         done,
    output reg         error,
    output reg  [31:0] read_data,

    output reg         bus_req,
    output reg         bus_we,
    output reg  [31:0] bus_addr,
    output reg  [31:0] bus_wdata,
    output reg  [3:0]  bus_wstrb,
    input  wire [31:0] bus_rdata,
    input  wire        bus_ready,
    input  wire        bus_error
);
    reg active_q;
    reg [1:0] address_low_q;

    assign busy = active_q;

    // While active, the captured request attributes are driven from the
    // transaction registers rather than the caller's potentially changed
    // pipeline signals.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            active_q      <= 1'b0;
            done          <= 1'b0;
            error         <= 1'b0;
            read_data     <= 32'b0;
            bus_req       <= 1'b0;
            bus_addr      <= 32'b0;
            bus_we        <= 1'b0;
            bus_wdata     <= 32'b0;
            bus_wstrb     <= 4'b0;
            address_low_q <= 2'b0;
        end else begin
            done  <= 1'b0;
            error <= 1'b0;

            if (!active_q) begin
                bus_req <= 1'b0;
                if (start) begin
                    active_q      <= 1'b1;
                    bus_req       <= 1'b1;
                    // Strobes are word lanes. Present the containing aligned
                    // word address so subword stores do not shift their lane
                    // twice in a byte-addressable memory.
                    bus_addr      <= {address[31:2], 2'b00};
                    bus_we        <= write_enable;
                    bus_wdata     <= write_data;
                    bus_wstrb     <= (access_size == 2'd0)
                                   ? (1'b1 << address[1:0])
                                   : (access_size == 2'd1)
                                     ? (address[1] ? 4'b1100 : 4'b0011)
                                     : 4'b1111;
                    address_low_q <= address[1:0];
                    if (access_size == 2'd0)
                        bus_wdata <= {24'b0, write_data[7:0]}
                                   << (address[1:0] * 8);
                    else if (access_size == 2'd1)
                        bus_wdata <= {16'b0, write_data[15:0]}
                                   << (address[1] * 16);
                    else
                        bus_wdata <= write_data;
                end
            end else begin
                if (bus_ready) begin
                    active_q  <= 1'b0;
                    bus_req   <= 1'b0;
                    done      <= 1'b1;
                    read_data <= bus_rdata;
                end else if (bus_error) begin
                    active_q  <= 1'b0;
                    bus_req   <= 1'b0;
                    error     <= 1'b1;
                end
            end
        end
    end
endmodule

