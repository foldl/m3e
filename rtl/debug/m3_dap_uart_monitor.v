`timescale 1ns/1ps

// Temporary bring-up aid for the Tang-20K DAP.
//
// Transmit A5, current debug_state, observed-phase bitmask, 5A periodically.
// The phase bitmask retains any phase visited since reset:
//   bit 0: line-reset tail observed
//   bits 1-6: SWD phase 1-6 observed
module m3_dap_uart_monitor #(
    parameter integer CLK_HZ = 13_500_000,
    parameter integer BAUD = 115_200,
    parameter integer FRAME_GAP_CYCLES = 13_500
) (
    input  wire       clk,
    input  wire       reset_n,
    input  wire [7:0] dap_state,
    output reg        uart_txd
);
    localparam integer BIT_CYCLES = (CLK_HZ + (BAUD / 2)) / BAUD;

    localparam [1:0] UART_IDLE  = 2'd0;
    localparam [1:0] UART_START = 2'd1;
    localparam [1:0] UART_DATA  = 2'd2;
    localparam [1:0] UART_STOP  = 2'd3;

    reg [15:0] baud_count_q;
    reg        baud_tick;
    reg [1:0]  uart_phase_q;
    reg [2:0]  frame_index_q;
    reg [2:0]  bit_index_q;
    reg [7:0]  shift_q;
    reg [31:0] frame_gap_q;
    reg [6:0]  phase_seen_q;

    wire [2:0] swd_phase = dap_state[7:5];

    function [7:0] frame_byte;
        input [2:0] index;
        input [7:0] state;
        input [6:0] phase_seen;
        begin
            case (index)
                3'd0: frame_byte = 8'hA5;
                3'd1: frame_byte = state;
                3'd2: frame_byte = {1'b0, phase_seen};
                default: frame_byte = 8'h5A;
            endcase
        end
    endfunction

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            baud_count_q    <= 16'b0;
            baud_tick       <= 1'b0;
            uart_phase_q    <= UART_IDLE;
            frame_index_q   <= 3'b0;
            bit_index_q     <= 3'b0;
            shift_q         <= 8'b0;
            frame_gap_q     <= 32'b0;
            phase_seen_q    <= 7'b0;
            uart_txd        <= 1'b1;
        end else begin
            baud_tick <= 1'b0;

            if (swd_phase != 3'b0)
                phase_seen_q[swd_phase] <= 1'b1;
            if (dap_state[0])
                phase_seen_q[0] <= 1'b1;

            if (baud_count_q == BIT_CYCLES - 1) begin
                baud_count_q <= 16'b0;
                baud_tick    <= 1'b1;
            end else begin
                baud_count_q <= baud_count_q + 1'b1;
            end

            if (frame_gap_q != 32'b0)
                frame_gap_q <= frame_gap_q - 1'b1;

            if (baud_tick) begin
                case (uart_phase_q)
                    UART_IDLE: begin
                        uart_txd <= 1'b1;
                        if (frame_gap_q == 32'b0) begin
                            frame_index_q <= 3'b0;
                            uart_phase_q  <= UART_START;
                        end
                    end

                    UART_START: begin
                        uart_txd    <= 1'b0;
                        shift_q     <= frame_byte(
                            frame_index_q, dap_state, phase_seen_q);
                        bit_index_q <= 3'b0;
                        uart_phase_q <= UART_DATA;
                    end

                    UART_DATA: begin
                        uart_txd <= shift_q[0];
                        shift_q  <= {1'b0, shift_q[7:1]};
                        if (bit_index_q == 3'd7) begin
                            bit_index_q <= 3'b0;
                            uart_phase_q <= UART_STOP;
                        end else begin
                            bit_index_q <= bit_index_q + 1'b1;
                        end
                    end

                    default: begin
                        uart_txd <= 1'b1;
                        if (frame_index_q == 3'd3) begin
                            frame_gap_q <= FRAME_GAP_CYCLES;
                            uart_phase_q <= UART_IDLE;
                        end else begin
                            frame_index_q <= frame_index_q + 1'b1;
                            uart_phase_q <= UART_START;
                        end
                    end
                endcase
            end
        end
    end
endmodule
