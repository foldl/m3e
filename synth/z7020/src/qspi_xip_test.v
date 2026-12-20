`timescale 1ns/1ps

// Standalone hardware test for the stateless W25Q64 3Bh dual-output XIP
// transport. It reads four addresses through the normal single-lane
// instruction/address header and two-lane data phase. Each sampled 16-byte line
// is reported over UART with a short binary frame so the host can distinguish
// a bus failure from an analyzer decode issue without building the full SoC.
module qspi_xip_test (
    input  wire       clk,
    input  wire       reset_n,
    output wire       spi_sclk,
    output wire       spi_cs_n,
    inout  wire [3:0] spi_io,
    output reg        uart_txd
);
    localparam integer UART_BIT_CYCLES = 347; // 40 MHz / 115200 baud.
    localparam integer BUS_CLOCK_DIV = 52;
    localparam [1:0] REPORT_IDLE = 2'd0;
    localparam [1:0] REPORT_START = 2'd1;
    localparam [1:0] REPORT_WAIT = 2'd2;
    localparam [2:0] SEQ_WAIT = 3'd0;
    localparam [2:0] SEQ_LOW = 3'd1;
    localparam [2:0] SEQ_HIGH = 3'd2;
    localparam [2:0] SEQ_HOLD = 3'd3;
    localparam [2:0] SEQ_RECOVER = 3'd4;
    localparam [2:0] SEQ_DONE = 3'd5;

    reg        start_q;
    reg [2:0]  request_q;
    reg [15:0] gap_q;
    wire       busy;
    wire       done;
    wire [127:0] line_data;
    wire       done_pulse = done && (request_q != 2'd0);

    wire [23:0] address =
        (request_q == 3'd1) ? 24'h000000 :
        (request_q == 3'd2) ? 24'h000080 :
        (request_q == 3'd3) ? 24'h0000C0 : 24'h000040;
    wire [3:0] reader_io_out;
    wire [3:0] reader_io_oe;
    wire       reader_sclk;
    wire       reader_cs_n;
    wire       reader_reset_n;

    reg [2:0]  seq_state_q;
    reg [1:0]  seq_frame_q;
    reg [2:0]  seq_bit_q;
    reg [6:0]  seq_half_q;
    reg [15:0] seq_wait_q;
    reg [7:0]  seq_byte_q;
    reg        seq_busy_q;
    reg        seq_sclk_q;
    reg        seq_cs_n_q;
    reg [3:0]  seq_io_out_q;
    reg [3:0]  seq_io_oe_q;
    reg [3:0]  bus_io_out;
    reg [3:0]  bus_io_oe;

    always @* begin
        if (seq_busy_q) begin
            bus_io_out = seq_io_out_q;
            bus_io_oe  = seq_io_oe_q;
        end else begin
            bus_io_out = reader_io_out;
            bus_io_oe  = reader_io_oe;
        end
    end

    assign spi_sclk = seq_busy_q ? seq_sclk_q : reader_sclk;
    assign spi_cs_n = seq_busy_q ? seq_cs_n_q : reader_cs_n;
    assign spi_io[0] = bus_io_oe[0] ? bus_io_out[0] : 1'bz;
    assign spi_io[1] = bus_io_oe[1] ? bus_io_out[1] : 1'bz;
    assign spi_io[2] = bus_io_oe[2] ? bus_io_out[2] : 1'bz;
    assign spi_io[3] = bus_io_oe[3] ? bus_io_out[3] : 1'bz;
    assign reader_reset_n = reset_n && !seq_busy_q;

    m3_w25q64_line_reader #(
        .CLOCK_DIV(BUS_CLOCK_DIV)
    ) reader (
        .clk(clk),
        .reset_n(reader_reset_n),
        .start(start_q),
        .dual_mode(1'b1),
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

    // Establish a known flash state before the standalone XIP test begins:
    // eight quad-high clocks exit QPI/continuous mode, then the W25Q64 reset
    // sequence is sent as 66h followed by 99h. The final recovery wait covers
    // tRST at both 13.5 MHz and 40 MHz fabric clocks.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            seq_state_q  <= SEQ_WAIT;
            seq_frame_q  <= 2'd0;
            seq_bit_q    <= 3'd0;
            seq_half_q   <= 7'd0;
            seq_wait_q   <= 16'd0;
            seq_byte_q   <= 8'hFF;
            seq_busy_q   <= 1'b1;
            seq_sclk_q   <= 1'b0;
            seq_cs_n_q   <= 1'b1;
            seq_io_out_q <= 4'b1111;
            seq_io_oe_q  <= 4'b0000;
        end else begin
            case (seq_state_q)
                SEQ_WAIT: begin
                    seq_busy_q  <= 1'b1;
                    seq_sclk_q  <= 1'b0;
                    seq_cs_n_q  <= 1'b1;
                    seq_io_oe_q <= 4'b0000;
                    if (seq_wait_q == 16'd255) begin
                        seq_wait_q   <= 16'd0;
                        seq_frame_q  <= 2'd0;
                        seq_bit_q    <= 3'd0;
                        seq_half_q   <= 7'd0;
                        seq_byte_q   <= 8'hFF;
                        seq_cs_n_q   <= 1'b0;
                        seq_io_out_q <= 4'b1111;
                        seq_io_oe_q  <= 4'b1111;
                        seq_state_q  <= SEQ_LOW;
                    end else begin
                        seq_wait_q <= seq_wait_q + 16'd1;
                    end
                end

                SEQ_LOW: begin
                    seq_sclk_q <= 1'b0;
                    if (seq_half_q == BUS_CLOCK_DIV - 1) begin
                        seq_half_q <= 7'd0;
                        seq_sclk_q <= 1'b1;
                        seq_state_q <= SEQ_HIGH;
                    end else begin
                        seq_half_q <= seq_half_q + 7'd1;
                    end
                end

                SEQ_HIGH: begin
                    if (seq_half_q == BUS_CLOCK_DIV - 1) begin
                        seq_half_q <= 7'd0;
                        seq_sclk_q <= 1'b0;
                        if (seq_bit_q == 3'd7) begin
                            seq_cs_n_q <= 1'b1;
                            seq_state_q <= SEQ_HOLD;
                        end else begin
                            seq_bit_q <= seq_bit_q + 3'd1;
                            if (seq_frame_q == 2'd0)
                                seq_io_out_q <= 4'b1111;
                            else
                                seq_io_out_q <= {
                                    3'b111,
                                    seq_byte_q[7 - seq_bit_q - 1]
                                };
                            seq_state_q <= SEQ_LOW;
                        end
                    end else begin
                        seq_half_q <= seq_half_q + 7'd1;
                    end
                end

                SEQ_HOLD: begin
                    seq_sclk_q <= 1'b0;
                    seq_cs_n_q <= 1'b1;
                    if (seq_wait_q == 16'd255) begin
                        seq_wait_q <= 16'd0;
                        if (seq_frame_q == 2'd0) begin
                            seq_frame_q <= 2'd1;
                            seq_byte_q  <= 8'h66;
                        end else if (seq_frame_q == 2'd1) begin
                            seq_frame_q <= 2'd2;
                            seq_byte_q  <= 8'h99;
                        end else begin
                            seq_state_q <= SEQ_RECOVER;
                        end
                        if (seq_frame_q != 2'd2) begin
                            seq_bit_q    <= 3'd0;
                            seq_half_q   <= 7'd0;
                            seq_cs_n_q   <= 1'b0;
                            seq_io_oe_q  <= 4'b1111;
                            seq_io_out_q <= {
                                3'b111,
                                (seq_frame_q == 2'd1) ?
                                    1'b1 : 1'b0
                            };
                            seq_state_q <= SEQ_LOW;
                        end
                    end else begin
                        seq_wait_q <= seq_wait_q + 16'd1;
                    end
                end

                SEQ_RECOVER: begin
                    seq_sclk_q  <= 1'b0;
                    seq_cs_n_q  <= 1'b1;
                    seq_io_oe_q <= 4'b0000;
                    if (seq_wait_q == 16'd4095) begin
                        seq_busy_q  <= 1'b0;
                        seq_state_q <= SEQ_DONE;
                    end else begin
                        seq_wait_q <= seq_wait_q + 16'd1;
                    end
                end

                default: begin
                    seq_sclk_q  <= 1'b0;
                    seq_cs_n_q  <= 1'b1;
                    seq_io_oe_q <= 4'b0000;
                end
            endcase
        end
    end

    reg [127:0] report_shift_q;
    reg [2:0]   report_id_q;
    reg [1:0]   report_state_q;
    reg [5:0]   report_index_q;
    reg         report_busy_q;
    reg         uart_start_q;
    reg [7:0]   uart_data_q;
    reg [9:0]   uart_shift_q;
    reg [3:0]   uart_bit_q;
    reg [8:0]   uart_cycle_q;
    reg         uart_busy_q;
    reg         uart_done_q;

    reg [7:0] report_byte;
    always @* begin
        if (report_index_q == 6'd0)
            report_byte = 8'hA5;
        else if (report_index_q == 6'd1)
            report_byte = {5'b0, report_id_q};
        else if (report_index_q < 6'd18)
            report_byte = report_shift_q[7:0];
        else
            report_byte = 8'h5A;
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            start_q      <= 1'b0;
            request_q    <= 3'd0;
            gap_q        <= 16'd0;
        end else begin
            start_q <= 1'b0;

            if ((request_q == 3'd0) && !seq_busy_q) begin
                if (gap_q != 16'hFFFF)
                    gap_q <= gap_q + 16'd1;
                if (gap_q == 16'd255) begin
                    request_q <= 3'd1;
                    start_q   <= 1'b1;
                end
            end else if (done_pulse) begin
                if (request_q < 3'd4) begin
                    request_q <= request_q + 3'd1;
                    gap_q     <= 16'd0;
                end else begin
                    request_q <= 3'd5;
                    gap_q     <= 16'd0;
                end
            end else if ((request_q == 3'd5) && !report_busy_q) begin
                // Repeat the four-line diagnostic after its UART report so
                // the analyzer can be armed after FPGA configuration.
                if (gap_q == 16'd255) begin
                    request_q <= 3'd1;
                    start_q   <= 1'b1;
                    gap_q     <= 16'd0;
                end else begin
                    gap_q <= gap_q + 16'd1;
                end
            end else if ((request_q >= 3'd2) && (request_q <= 3'd4) &&
                         !busy && !report_busy_q) begin
                if (gap_q == 16'd255) begin
                    start_q <= 1'b1;
                    gap_q   <= 16'd0;
                end else begin
                    gap_q <= gap_q + 16'd1;
                end
            end
        end
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            report_shift_q <= 128'b0;
            report_id_q    <= 3'd0;
            report_state_q <= REPORT_IDLE;
            report_index_q <= 6'd0;
            report_busy_q  <= 1'b0;
            uart_start_q   <= 1'b0;
            uart_data_q    <= 8'b0;
        end else begin
            uart_start_q <= 1'b0;

            if (done_pulse) begin
                report_shift_q <= line_data;
                report_id_q    <= request_q;
                report_index_q <= 6'd0;
                report_busy_q  <= 1'b1;
                report_state_q <= REPORT_START;
            end else begin
                case (report_state_q)
                    REPORT_IDLE: begin
                        report_busy_q <= 1'b0;
                    end

                    REPORT_START: begin
                        uart_data_q    <= report_byte;
                        uart_start_q   <= 1'b1;
                        report_state_q <= REPORT_WAIT;
                    end

                    REPORT_WAIT: begin
                        if (uart_done_q) begin
                            if (report_index_q == 6'd18) begin
                                report_busy_q  <= 1'b0;
                                report_state_q <= REPORT_IDLE;
                            end else begin
                                report_index_q <= report_index_q + 6'd1;
                                if ((report_index_q >= 6'd2) &&
                                    (report_index_q < 6'd17))
                                    report_shift_q <= {
                                        8'b0, report_shift_q[127:8]
                                    };
                                report_state_q <= REPORT_START;
                            end
                        end
                    end

                    default: begin
                        report_busy_q  <= 1'b0;
                        report_state_q <= REPORT_IDLE;
                    end
                endcase
            end
        end
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            uart_txd     <= 1'b1;
            uart_shift_q <= 10'h3FF;
            uart_bit_q   <= 4'd0;
            uart_cycle_q <= 9'd0;
            uart_busy_q  <= 1'b0;
            uart_done_q  <= 1'b0;
        end else begin
            uart_done_q <= 1'b0;

            if (!uart_busy_q) begin
                uart_txd <= 1'b1;
                if (uart_start_q) begin
                    uart_shift_q <= {1'b1, uart_data_q, 1'b0};
                    uart_bit_q   <= 4'd0;
                    uart_cycle_q <= 9'd0;
                    uart_busy_q  <= 1'b1;
                    uart_txd     <= 1'b0;
                end
            end else if (uart_cycle_q == UART_BIT_CYCLES - 1) begin
                uart_cycle_q <= 9'd0;
                if (uart_bit_q == 4'd9) begin
                    uart_busy_q <= 1'b0;
                    uart_txd    <= 1'b1;
                    uart_done_q <= 1'b1;
                end else begin
                    uart_shift_q <= {1'b1, uart_shift_q[9:1]};
                    uart_txd     <= uart_shift_q[1];
                    uart_bit_q   <= uart_bit_q + 4'd1;
                end
            end else begin
                uart_cycle_q <= uart_cycle_q + 9'd1;
            end
        end
    end
endmodule
