`timescale 1ns/1ps

// Standalone W25Q64 transport test. This design intentionally contains no
// CPU, cache, AHB fabric, or debug bridge. It repeatedly checks the JEDEC ID,
// two standard 03h reads, and one 6Bh quad-output read.
module min_spi_qspi_test (
    input  wire       clk,
    input  wire       reset_n,

    output wire       qspi_sclk,
    output wire       qspi_cs_n,
    inout  wire [3:0] qspi_io,

    output wire [3:0] status_led,
    output wire       uart_txd
);
    localparam integer HALF_DIV = 26;

    localparam [2:0] FRAME_SEND = 3'd0;
    localparam [2:0] FRAME_READ = 3'd1;
    localparam [2:0] FRAME_QUAD = 3'd2;

    localparam [4:0] OP_POWER_DELAY = 5'd0;
    localparam [4:0] OP_RE_START     = 5'd1;
    localparam [4:0] OP_RE_WAIT      = 5'd2;
    localparam [4:0] OP_RE_GAP       = 5'd3;
    localparam [4:0] OP_RST_START    = 5'd4;
    localparam [4:0] OP_RST_WAIT     = 5'd5;
    localparam [4:0] OP_RST_GAP      = 5'd6;
    localparam [4:0] OP_ID_START     = 5'd7;
    localparam [4:0] OP_ID_WAIT      = 5'd8;
    localparam [4:0] OP_R0_START     = 5'd9;
    localparam [4:0] OP_R0_WAIT      = 5'd10;
    localparam [4:0] OP_R80_START    = 5'd11;
    localparam [4:0] OP_R80_WAIT     = 5'd12;
    localparam [4:0] OP_Q80_START    = 5'd13;
    localparam [4:0] OP_Q80_WAIT     = 5'd14;
    localparam [4:0] OP_REPEAT_DELAY = 5'd15;
    localparam [4:0] OP_SR2_START    = 5'd16;
    localparam [4:0] OP_SR2_WAIT     = 5'd17;

    localparam [3:0] F_IDLE  = 4'd0;
    localparam [3:0] F_ASSERT = 4'd1;
    localparam [3:0] F_LOW   = 4'd2;
    localparam [3:0] F_HIGH  = 4'd3;
    localparam [3:0] F_BYTE  = 4'd4;
    localparam [3:0] F_HOLD  = 4'd5;
    localparam [3:0] F_GAP   = 4'd6;

    localparam [2:0] TEST_ID  = 3'd1;
    localparam [2:0] TEST_R0  = 3'd2;
    localparam [2:0] TEST_R80 = 3'd3;
    localparam [2:0] TEST_Q80 = 3'd4;
    localparam [2:0] TEST_RST_EN = 3'd5;
    localparam [2:0] TEST_RST    = 3'd6;
    localparam [2:0] TEST_SR2    = 3'd7;

    reg [4:0]  op_state_q;
    reg [13:0] delay_q;
    reg        frame_start_q;

    reg [3:0]  frame_state_q;
    reg [1:0]  frame_kind_q;
    reg [7:0]  frame_opcode_q;
    reg        frame_addr_en_q;
    reg [23:0] frame_addr_q;
    reg [8:0]  frame_read_len_q;
    reg [8:0]  frame_byte_q;
    reg [2:0]  frame_bit_q;
    reg [7:0]  frame_tx_q;
    reg [7:0]  frame_rx_shift_q;
    reg [11:0] half_count_q;
    reg        frame_done_q;
    reg        frame_rx_valid_q;
    reg [7:0]  frame_rx_data_q;
    reg        qspi_cs_q;
    reg        qspi_sclk_q;

    reg [2:0]  active_test_q;
    reg [7:0]  test_rx_index_q;
    reg        test_mismatch_q;
    reg        id_ok_q;
    reg        read0_ok_q;
    reg        read80_ok_q;
    reg        quad80_ok_q;
    reg        uart_busy_q;
    reg [9:0]  uart_shift_q;
    reg [3:0]  uart_bit_q;
    reg [7:0]  uart_div_q;
    reg        uart_txd_q;
    wire       clk_sys;

    CLKDIV sys_clock_divider (
        .HCLKIN(clk),
        .RESETN(reset_n),
        .CALIB(1'b0),
        .CLKOUT(clk_sys)
    );
    defparam sys_clock_divider.DIV_MODE = "2";

    wire frame_tick = (half_count_q == HALF_DIV - 1);
    wire [8:0] frame_header_bytes =
        frame_addr_en_q ? 9'd4 : 9'd1;
    wire frame_in_header =
        frame_byte_q < frame_header_bytes;
    wire frame_quad_dummy =
        (frame_kind_q == FRAME_QUAD) &&
        (frame_byte_q == frame_header_bytes);
    wire frame_quad_data =
        (frame_kind_q == FRAME_QUAD) &&
        (frame_byte_q > frame_header_bytes);
    wire frame_single_data =
        (frame_kind_q == FRAME_READ) &&
        !frame_in_header;
    wire [8:0] frame_next_byte = frame_byte_q + 9'd1;
    wire frame_last_byte =
        (frame_kind_q == FRAME_SEND) ?
            (frame_next_byte == frame_header_bytes) :
        (frame_kind_q == FRAME_READ) ?
            (frame_next_byte ==
             (frame_header_bytes + frame_read_len_q)) :
            (frame_next_byte ==
             (frame_header_bytes + 9'd1 + frame_read_len_q));
    wire [3:0] frame_bits_in_byte =
        frame_quad_data ? 4'd2 : 4'd8;
    wire frame_tx_bit = frame_tx_q[7 - frame_bit_q];
    wire [3:0] frame_io_out =
        (frame_in_header || frame_quad_dummy) ?
            {2'b11, 1'b0, frame_tx_bit} :
            {1'b1, 1'b1, 1'b0, 1'b0};
    wire frame_quad_turnaround =
        (frame_kind_q == FRAME_QUAD) &&
        !frame_in_header;
    wire [3:0] frame_io_oe =
        frame_quad_turnaround ? 4'b0000 :
        frame_in_header ?
            {2'b11, 1'b0, 1'b1} :
                          {2'b11, 1'b0, 1'b0};

    assign qspi_sclk = qspi_sclk_q;
    assign qspi_cs_n = qspi_cs_q;
    assign qspi_io[0] = frame_io_oe[0] ? frame_io_out[0] : 1'bz;
    assign qspi_io[1] = frame_io_oe[1] ? frame_io_out[1] : 1'bz;
    assign qspi_io[2] = frame_io_oe[2] ? frame_io_out[2] : 1'bz;
    assign qspi_io[3] = frame_io_oe[3] ? frame_io_out[3] : 1'bz;

    assign status_led = {
        quad80_ok_q,
        read80_ok_q,
        read0_ok_q,
        id_ok_q
    };
    assign uart_txd = uart_txd_q;

    function [7:0] frame_byte_value;
        input [7:0] index;
        input [7:0] opcode;
        input       address_enable;
        input [23:0] address;
        begin
            if (index == 8'd0)
                frame_byte_value = opcode;
            else if (address_enable && index == 8'd1)
                frame_byte_value = address[23:16];
            else if (address_enable && index == 8'd2)
                frame_byte_value = address[15:8];
            else if (address_enable && index == 8'd3)
                frame_byte_value = address[7:0];
            else
                frame_byte_value = 8'h00;
        end
    endfunction

    function [7:0] expected_byte;
        input [2:0] test_id;
        input [7:0] index;
        begin
            expected_byte = 8'hFF;
            case (test_id)
                TEST_ID: begin
                    case (index)
                        8'd0: expected_byte = 8'hEF;
                        8'd1: expected_byte = 8'h40;
                        8'd2: expected_byte = 8'h17;
                        default: expected_byte = 8'hFF;
                    endcase
                end
                TEST_R0: begin
                    case (index[3:0])
                        4'h0: expected_byte = 8'h83;
                        4'h1: expected_byte = 8'h60;
                        4'h2: expected_byte = 8'h70;
                        4'h3: expected_byte = 8'h47;
                        4'h4: expected_byte = 8'h01;
                        4'h5: expected_byte = 8'h22;
                        4'h6: expected_byte = 8'hF7;
                        4'h7: expected_byte = 8'hE7;
                        4'h8: expected_byte = 8'h30;
                        4'h9: expected_byte = 8'hB1;
                        4'hA: expected_byte = 8'h43;
                        4'hB: expected_byte = 8'h68;
                        4'hC: expected_byte = 8'hDA;
                        4'hD: expected_byte = 8'h07;
                        4'hE: expected_byte = 8'hFC;
                        default: expected_byte = 8'hD4;
                    endcase
                end
                TEST_R80, TEST_Q80: begin
                    case (index[3:0])
                        4'h0: expected_byte = 8'h83;
                        4'h1: expected_byte = 8'h60;
                        4'h2: expected_byte = 8'h70;
                        4'h3: expected_byte = 8'h47;
                        4'h4: expected_byte = 8'h01;
                        4'h5: expected_byte = 8'h22;
                        4'h6: expected_byte = 8'hF7;
                        4'h7: expected_byte = 8'hE7;
                        4'h8: expected_byte = 8'h30;
                        4'h9: expected_byte = 8'hB1;
                        4'hA: expected_byte = 8'h43;
                        4'hB: expected_byte = 8'h68;
                        4'hC: expected_byte = 8'hDA;
                        4'hD: expected_byte = 8'h07;
                        4'hE: expected_byte = 8'hFC;
                        default: expected_byte = 8'hD4;
                    endcase
                end
                default: expected_byte = 8'hFF;
            endcase
        end
    endfunction

    always @(posedge clk_sys or negedge reset_n) begin
        if (!reset_n) begin
            frame_state_q       <= F_IDLE;
            frame_kind_q        <= FRAME_SEND;
            frame_opcode_q      <= 8'h00;
            frame_addr_en_q     <= 1'b0;
            frame_addr_q        <= 24'h000000;
            frame_read_len_q    <= 9'd0;
            frame_byte_q        <= 9'd0;
            frame_bit_q         <= 3'd0;
            frame_tx_q          <= 8'h00;
            frame_rx_shift_q    <= 8'h00;
            half_count_q        <= 12'd0;
            frame_done_q        <= 1'b0;
            frame_rx_valid_q    <= 1'b0;
            frame_rx_data_q     <= 8'h00;
            qspi_cs_q           <= 1'b1;
            qspi_sclk_q         <= 1'b0;
        end else begin
            frame_done_q     <= 1'b0;
            frame_rx_valid_q <= 1'b0;

            case (frame_state_q)
                F_IDLE: begin
                    qspi_cs_q   <= 1'b1;
                    qspi_sclk_q <= 1'b0;
                    half_count_q <= 12'd0;
                    if (frame_start_q) begin
                        frame_kind_q        <=
                            (active_test_q == TEST_ID ||
                             active_test_q == TEST_R0 ||
                             active_test_q == TEST_R80 ||
                             active_test_q == TEST_SR2) ? FRAME_READ :
                            (active_test_q == TEST_Q80) ? FRAME_QUAD :
                                                          FRAME_SEND;
                        frame_opcode_q      <=
                            (active_test_q == TEST_ID) ? 8'h9F :
                            (active_test_q == TEST_SR2) ? 8'h35 :
                            (active_test_q == TEST_R0 ||
                             active_test_q == TEST_R80) ? 8'h03 :
                            (active_test_q == TEST_Q80) ? 8'h6B :
                            (active_test_q == TEST_RST_EN) ? 8'h66 : 8'h99;
                        frame_addr_en_q     <=
                            (active_test_q == TEST_R0 ||
                             active_test_q == TEST_R80 ||
                             active_test_q == TEST_Q80);
                        frame_addr_q        <=
                            (active_test_q == TEST_R0) ? 24'h000100 :
                            (active_test_q == TEST_R80 ||
                             active_test_q == TEST_Q80) ?
                                24'h000100 : 24'h000000;
                        frame_read_len_q    <=
                            (active_test_q == TEST_ID) ? 9'd3 :
                            (active_test_q == TEST_SR2) ? 9'd1 : 9'd16;
                        frame_byte_q        <= 9'd0;
                        frame_bit_q         <= 3'd0;
                        frame_tx_q          <=
                            (active_test_q == TEST_ID) ? 8'h9F :
                            (active_test_q == TEST_SR2) ? 8'h35 :
                            (active_test_q == TEST_R0 ||
                             active_test_q == TEST_R80) ? 8'h03 :
                            (active_test_q == TEST_Q80) ? 8'h6B :
                            (active_test_q == TEST_RST_EN) ? 8'h66 : 8'h99;
                        frame_rx_shift_q    <= 8'h00;
                        frame_state_q       <= F_ASSERT;
                    end
                end

                F_ASSERT: begin
                    qspi_cs_q <= 1'b0;
                    qspi_sclk_q <= 1'b0;
                    if (frame_tick) begin
                        half_count_q <= 12'd0;
                        frame_state_q <= F_LOW;
                    end else begin
                        half_count_q <= half_count_q + 12'd1;
                    end
                end

                F_LOW: begin
                    qspi_sclk_q <= 1'b0;
                    if (frame_tick) begin
                        half_count_q <= 12'd0;
                        qspi_sclk_q <= 1'b1;
                        if (frame_single_data)
                            frame_rx_shift_q <= {
                                frame_rx_shift_q[6:0],
                                qspi_io[1]
                            };
                        else if (frame_quad_data)
                            frame_rx_shift_q <= {
                                frame_rx_shift_q[3:0],
                                qspi_io[3], qspi_io[2],
                                qspi_io[1], qspi_io[0]
                            };
                        frame_state_q <= F_HIGH;
                    end else begin
                        half_count_q <= half_count_q + 12'd1;
                    end
                end

                F_HIGH: begin
                    if (frame_tick) begin
                        half_count_q <= 12'd0;
                        qspi_sclk_q <= 1'b0;
                        if ((frame_bit_q + 3'd1) ==
                            frame_bits_in_byte) begin
                            frame_bit_q <= 3'd0;
                            frame_state_q <= F_BYTE;
                        end else begin
                            frame_bit_q <= frame_bit_q + 3'd1;
                            frame_state_q <= F_LOW;
                        end
                    end else begin
                        half_count_q <= half_count_q + 12'd1;
                    end
                end

                F_BYTE: begin
                    if (frame_single_data || frame_quad_data) begin
                        frame_rx_data_q  <= frame_rx_shift_q;
                        frame_rx_valid_q <= 1'b1;
                        frame_rx_shift_q <= 8'h00;
                    end
                    frame_byte_q <= frame_next_byte;
                    frame_tx_q <= frame_byte_value(
                        frame_next_byte,
                        frame_opcode_q,
                        frame_addr_en_q,
                        frame_addr_q
                    );
                    if (frame_last_byte) begin
                        frame_state_q <= F_HOLD;
                    end else begin
                        frame_state_q <= F_LOW;
                    end
                end

                F_HOLD: begin
                    qspi_cs_q <= 1'b1;
                    qspi_sclk_q <= 1'b0;
                    if (frame_tick) begin
                        half_count_q <= 12'd0;
                        frame_state_q <= F_GAP;
                    end else begin
                        half_count_q <= half_count_q + 12'd1;
                    end
                end

                F_GAP: begin
                    qspi_cs_q <= 1'b1;
                    if (frame_tick) begin
                        half_count_q <= 12'd0;
                        frame_done_q <= 1'b1;
                        frame_state_q <= F_IDLE;
                    end else begin
                        half_count_q <= half_count_q + 12'd1;
                    end
                end

                default: frame_state_q <= F_IDLE;
            endcase
        end
    end

    always @(posedge clk_sys or negedge reset_n) begin
        if (!reset_n) begin
            test_rx_index_q  <= 8'd0;
            test_mismatch_q  <= 1'b0;
        end else if (frame_start_q) begin
            test_rx_index_q  <= 8'd0;
            test_mismatch_q  <= 1'b0;
        end else if (frame_rx_valid_q) begin
            if (frame_rx_data_q != expected_byte(
                    active_test_q, test_rx_index_q))
                test_mismatch_q <= 1'b1;
            test_rx_index_q <= test_rx_index_q + 8'd1;
        end
    end

    always @(posedge clk_sys or negedge reset_n) begin
        if (!reset_n) begin
            op_state_q    <= OP_POWER_DELAY;
            delay_q       <= 14'd0;
            frame_start_q <= 1'b0;
            active_test_q <= 3'd0;
            id_ok_q       <= 1'b0;
            read0_ok_q    <= 1'b0;
            read80_ok_q   <= 1'b0;
            quad80_ok_q   <= 1'b0;
            uart_busy_q   <= 1'b0;
            uart_shift_q  <= 10'h3FF;
            uart_bit_q    <= 4'd0;
            uart_div_q    <= 8'd0;
            uart_txd_q    <= 1'b1;
        end else begin
            frame_start_q <= 1'b0;
            if (!uart_busy_q && op_state_q == OP_REPEAT_DELAY &&
                delay_q == 14'd0) begin
                uart_busy_q  <= 1'b1;
                uart_shift_q <= {5'b11111, status_led, 1'b0};
                uart_bit_q   <= 4'd0;
                uart_div_q   <= 8'd0;
                uart_txd_q   <= 1'b0;
            end else if (uart_busy_q) begin
                if (uart_div_q == 8'd117) begin
                    uart_div_q <= 8'd0;
                    if (uart_bit_q == 4'd9) begin
                        uart_busy_q <= 1'b0;
                        uart_txd_q  <= 1'b1;
                    end else begin
                        uart_bit_q  <= uart_bit_q + 4'd1;
                        uart_shift_q <=
                            {1'b1, uart_shift_q[9:1]};
                        uart_txd_q <= uart_shift_q[1];
                    end
                end else begin
                    uart_div_q <= uart_div_q + 8'd1;
                end
            end

            case (op_state_q)
                OP_POWER_DELAY: begin
                    if (delay_q == 14'd2699) begin
                        delay_q <= 14'd0;
                        op_state_q <= OP_RE_START;
                    end else begin
                        delay_q <= delay_q + 14'd1;
                    end
                end

                OP_RE_START: begin
                    active_test_q   <= TEST_RST_EN;
                    frame_start_q   <= 1'b1;
                    op_state_q      <= OP_RE_WAIT;
                end
                OP_RE_WAIT: begin
                    if (frame_done_q) begin
                        delay_q <= 14'd0;
                        op_state_q <= OP_RE_GAP;
                    end
                end
                OP_RE_GAP: begin
                    if (delay_q == 14'd269) begin
                        delay_q <= 14'd0;
                        op_state_q <= OP_RST_START;
                    end else begin
                        delay_q <= delay_q + 14'd1;
                    end
                end

                OP_RST_START: begin
                    active_test_q <= TEST_RST;
                    frame_start_q <= 1'b1;
                    op_state_q <= OP_RST_WAIT;
                end
                OP_RST_WAIT: begin
                    if (frame_done_q) begin
                        delay_q <= 14'd0;
                        op_state_q <= OP_RST_GAP;
                    end
                end
                OP_RST_GAP: begin
                    if (delay_q == 14'd2699) begin
                        delay_q <= 14'd0;
                        op_state_q <= OP_ID_START;
                    end else begin
                        delay_q <= delay_q + 14'd1;
                    end
                end

                OP_ID_START: begin
                    active_test_q   <= TEST_ID;
                    frame_start_q   <= 1'b1;
                    op_state_q      <= OP_ID_WAIT;
                end
                OP_ID_WAIT: begin
                    if (frame_done_q) begin
                        id_ok_q <= !test_mismatch_q &&
                                   (test_rx_index_q == 8'd3);
                        op_state_q <= OP_SR2_START;
                    end
                end

                OP_SR2_START: begin
                    active_test_q <= TEST_SR2;
                    frame_start_q <= 1'b1;
                    op_state_q <= OP_SR2_WAIT;
                end
                OP_SR2_WAIT: begin
                    if (frame_done_q)
                        op_state_q <= OP_R0_START;
                end

                OP_R0_START: begin
                    active_test_q   <= TEST_R0;
                    frame_start_q   <= 1'b1;
                    op_state_q      <= OP_R0_WAIT;
                end
                OP_R0_WAIT: begin
                    if (frame_done_q) begin
                        read0_ok_q <= !test_mismatch_q &&
                                      (test_rx_index_q == 8'd16);
                        op_state_q <= OP_R80_START;
                    end
                end

                OP_R80_START: begin
                    active_test_q   <= TEST_R80;
                    frame_start_q   <= 1'b1;
                    op_state_q      <= OP_R80_WAIT;
                end
                OP_R80_WAIT: begin
                    if (frame_done_q) begin
                        read80_ok_q <= !test_mismatch_q &&
                                       (test_rx_index_q == 8'd16);
                        op_state_q <= OP_Q80_START;
                    end
                end

                OP_Q80_START: begin
                    active_test_q   <= TEST_Q80;
                    frame_start_q   <= 1'b1;
                    op_state_q      <= OP_Q80_WAIT;
                end
                OP_Q80_WAIT: begin
                    if (frame_done_q) begin
                        quad80_ok_q <= !test_mismatch_q &&
                                       (test_rx_index_q == 8'd16);
                        delay_q <= 14'd0;
                        op_state_q <= OP_REPEAT_DELAY;
                    end
                end

                OP_REPEAT_DELAY: begin
                    if (delay_q == 14'd13499) begin
                        delay_q <= 14'd0;
                        op_state_q <= OP_RE_START;
                    end else begin
                        delay_q <= delay_q + 14'd1;
                    end
                end

                default: op_state_q <= OP_POWER_DELAY;
            endcase
        end
    end
endmodule
