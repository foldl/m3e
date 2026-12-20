`timescale 1ns/1ps

// Standalone single-lane 03h hardware-harness test. It intentionally uses the
// same six QSPI pins and slow divider as the XIP diagnostic while avoiding
// dual-lane data entirely, so an analyzer can separate wiring/CS/MISO faults
// from 3Bh dual-output behavior.
module qspi_harness_test (
    input  wire       clk,
    input  wire       reset_n,
    output wire       spi_sclk,
    output wire       spi_cs_n,
    inout  wire [3:0] spi_io,
    output wire       uart_txd
);
    localparam integer BUS_CLOCK_DIV = 52;

    reg        start_q;
    reg [15:0] gap_q;
    reg [1:0]  request_q;
    wire       busy;
    wire       done;
    wire [127:0] line_data;
    wire       reader_sclk;
    wire       reader_cs_n;
    wire [3:0] reader_io_out;
    wire [3:0] reader_io_oe;

    wire [23:0] address =
        (request_q == 2'd0) ? 24'h000000 :
        (request_q == 2'd1) ? 24'h000080 :
        (request_q == 2'd2) ? 24'h0000C0 : 24'h000040;

    assign spi_sclk = reader_sclk;
    assign spi_cs_n = reader_cs_n;
    assign spi_io[0] = reader_io_oe[0] ? reader_io_out[0] : 1'bz;
    assign spi_io[1] = reader_io_oe[1] ? reader_io_out[1] : 1'bz;
    assign spi_io[2] = reader_io_oe[2] ? reader_io_out[2] : 1'bz;
    assign spi_io[3] = reader_io_oe[3] ? reader_io_out[3] : 1'bz;
    assign uart_txd = 1'b1;

    m3_w25q64_line_reader #(
        .CLOCK_DIV(BUS_CLOCK_DIV)
    ) reader (
        .clk(clk),
        .reset_n(reset_n),
        .start(start_q),
        .dual_mode(1'b0),
        .address(address),
        .spi_sclk(reader_sclk),
        .spi_cs_n(reader_cs_n),
        .spi_io_out(reader_io_out),
        .spi_io_oe(reader_io_oe),
        .spi_io_in(spi_io),
        .busy(busy),
        .done(done),
        .line_data(line_data)
    );

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            start_q   <= 1'b0;
            gap_q     <= 16'd0;
            request_q <= 2'd0;
        end else begin
            start_q <= 1'b0;
            if (done)
                request_q <= request_q + 2'd1;
            if (!busy && !start_q) begin
                if (gap_q == 16'd4095) begin
                    gap_q   <= 16'd0;
                    start_q <= 1'b1;
                end else begin
                    gap_q <= gap_q + 16'd1;
                end
            end
        end
    end
endmodule
