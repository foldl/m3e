`timescale 1ns/1ps

// APB UART with independent 16-byte transmit and receive FIFOs.
//
// The serial engine implements 8N1 framing. BAUDDIV is the number of system
// clocks in one serial bit; zero is treated as one so the design never stalls.
// APB transfers complete in the ACCESS phase and use PSTRB for byte writes.
module m3_uart (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        psel,
    input  wire        penable,
    input  wire        pwrite,
    input  wire [31:0] paddr,
    input  wire [31:0] pwdata,
    input  wire [3:0]  pstrb,
    output wire        pready,
    output reg  [31:0] prdata,
    output wire        pslverr,

    output wire        uart_txd,
    input  wire        uart_rxd,
    output wire        uart_irq
);
    localparam [11:0] REG_DATA       = 12'h000;
    localparam [11:0] REG_STATUS     = 12'h004;
    localparam [11:0] REG_CONTROL    = 12'h008;
    localparam [11:0] REG_BAUDDIV    = 12'h00C;
    localparam [11:0] REG_IRQ_ENABLE = 12'h010;
    localparam [11:0] REG_IRQ_STATUS = 12'h014;

    localparam [1:0] RX_IDLE  = 2'd0;
    localparam [1:0] RX_START = 2'd1;
    localparam [1:0] RX_DATA  = 2'd2;
    localparam [1:0] RX_STOP  = 2'd3;

    localparam        TX_IDLE = 1'b0;
    localparam        TX_SEND = 1'b1;

    reg [7:0]  tx_fifo_q [0:15];
    reg [7:0]  rx_fifo_q [0:15];
    reg [3:0]  tx_read_ptr_q;
    reg [3:0]  tx_write_ptr_q;
    reg [4:0]  tx_count_q;
    reg [3:0]  rx_read_ptr_q;
    reg [3:0]  rx_write_ptr_q;
    reg [4:0]  rx_count_q;

    reg        tx_state_q;
    reg [9:0]  tx_shift_q;
    reg [3:0]  tx_bit_index_q;
    reg [15:0] tx_baud_count_q;
    reg        uart_txd_q;

    reg [1:0]  rx_state_q;
    reg [3:0]  rx_bit_index_q;
    reg [15:0] rx_baud_count_q;
    reg [7:0]  rx_shift_q;
    reg        rx_meta_q;
    reg        rx_sync_q;
    reg        rx_sync_previous_q;

    reg [2:0]  control_q;
    reg [15:0] bauddiv_q;
    reg [4:0]  irq_enable_q;
    reg        tx_empty_event_q;
    reg        rx_overrun_q;
    reg        rx_frame_error_q;
    reg        tx_drop_q;

    wire [11:0] register_offset = paddr[11:0];
    wire        apb_access = psel && penable;
    wire        address_aligned = (register_offset[1:0] == 2'b00);
    wire        valid_register =
        (register_offset == REG_DATA) ||
        (register_offset == REG_STATUS) ||
        (register_offset == REG_CONTROL) ||
        (register_offset == REG_BAUDDIV) ||
        (register_offset == REG_IRQ_ENABLE) ||
        (register_offset == REG_IRQ_STATUS);
    wire        data_access = apb_access && address_aligned &&
                              (register_offset == REG_DATA);

    wire        tx_full = (tx_count_q == 5'd16);
    wire        tx_empty = (tx_count_q == 5'd0);
    wire        rx_full = (rx_count_q == 5'd16);
    wire        rx_empty = (rx_count_q == 5'd0);

    wire [15:0] baud_div_effective =
        (bauddiv_q == 16'd0) ? 16'd1 : bauddiv_q;
    wire [15:0] rx_half_div =
        (baud_div_effective == 16'd1)
        ? 16'd1
        : {1'b0, baud_div_effective[15:1]};

    wire        tx_start =
        (tx_state_q == TX_IDLE) &&
        control_q[0] && control_q[1] &&
        !tx_empty;
    wire        tx_push_request =
        data_access && pwrite && pstrb[0];
    wire        tx_push_allowed = tx_full ? tx_start : 1'b1;
    wire        tx_push = tx_push_request && tx_push_allowed;
    wire        tx_drop_event = tx_push_request && !tx_push_allowed;
    wire [4:0]  tx_count_next =
        tx_count_q + (tx_push ? 5'd1 : 5'd0) -
        (tx_start ? 5'd1 : 5'd0);

    wire        tx_bit_boundary =
        (tx_baud_count_q + 16'd1) >= baud_div_effective;

    wire        rx_fall_edge = rx_sync_previous_q && !rx_sync_q;
    wire        rx_enabled = control_q[0] && control_q[2];
    wire        rx_half_boundary =
        (rx_baud_count_q + 16'd1) >= rx_half_div;
    wire        rx_bit_boundary =
        (rx_baud_count_q + 16'd1) >= baud_div_effective;
    wire        rx_data_sample =
        (rx_state_q == RX_DATA) && rx_bit_boundary;
    wire        rx_stop_sample =
        (rx_state_q == RX_STOP) && rx_bit_boundary;
    wire        rx_apb_pop =
        data_access && !pwrite && !rx_empty;
    wire        rx_push_allowed = !rx_full || rx_apb_pop;
    wire        rx_push =
        rx_stop_sample && rx_sync_q && rx_push_allowed;
    wire        rx_overrun_event =
        rx_stop_sample && rx_sync_q && !rx_push_allowed;
    wire        rx_frame_error_event =
        rx_stop_sample && !rx_sync_q;
    wire [4:0]  rx_count_next =
        rx_count_q + (rx_push ? 5'd1 : 5'd0) -
        (rx_apb_pop ? 5'd1 : 5'd0);
    wire [7:0] rx_head = rx_fifo_q[rx_read_ptr_q];

    wire [31:0] status_value = {
        15'b0,
        tx_drop_q,
        rx_frame_error_q,
        rx_overrun_q,
        rx_count_q,
        tx_count_q,
        rx_empty,
        rx_full,
        tx_empty,
        tx_full
    };
    wire [31:0] irq_status_value = {
        27'b0,
        tx_drop_q,
        rx_frame_error_q,
        rx_overrun_q,
        tx_empty_event_q,
        !rx_empty
    };

    assign pready = apb_access;
    assign pslverr =
        apb_access && (!address_aligned || !valid_register);
    assign uart_txd = uart_txd_q;
    assign uart_irq =
        |(irq_enable_q & irq_status_value[4:0]);

    always @* begin
        prdata = 32'b0;
        if (address_aligned) begin
            case (register_offset)
                REG_DATA:
                    prdata = rx_empty ? 32'b0 :
                             {24'b0, rx_head};
                REG_STATUS:     prdata = status_value;
                REG_CONTROL:    prdata = {29'b0, control_q};
                REG_BAUDDIV:    prdata = {16'b0, bauddiv_q};
                REG_IRQ_ENABLE: prdata = {27'b0, irq_enable_q};
                REG_IRQ_STATUS: prdata = irq_status_value;
                default:        prdata = 32'b0;
            endcase
        end
    end

    // APB register side effects and sticky interrupt status.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            control_q        <= 3'b000;
            bauddiv_q        <= 16'd16;
            irq_enable_q     <= 5'b0;
            tx_empty_event_q <= 1'b0;
            rx_overrun_q     <= 1'b0;
            rx_frame_error_q <= 1'b0;
            tx_drop_q        <= 1'b0;
        end else begin
            if (apb_access && pwrite && address_aligned) begin
                case (register_offset)
                    REG_CONTROL: begin
                        if (pstrb[0])
                            control_q <= pwdata[2:0];
                    end
                    REG_BAUDDIV: begin
                        if (pstrb[0])
                            bauddiv_q[7:0] <= pwdata[7:0];
                        if (pstrb[1])
                            bauddiv_q[15:8] <= pwdata[15:8];
                    end
                    REG_IRQ_ENABLE: begin
                        if (pstrb[0])
                            irq_enable_q <= pwdata[4:0];
                    end
                    REG_IRQ_STATUS: begin
                        if (pstrb[0] && pwdata[1])
                            tx_empty_event_q <= 1'b0;
                        if (pstrb[0] && pwdata[2])
                            rx_overrun_q <= 1'b0;
                        if (pstrb[0] && pwdata[3])
                            rx_frame_error_q <= 1'b0;
                        if (pstrb[0] && pwdata[4])
                            tx_drop_q <= 1'b0;
                    end
                    default: begin
                    end
                endcase
            end

            if (rx_overrun_event)
                rx_overrun_q <= 1'b1;
            if (rx_frame_error_event)
                rx_frame_error_q <= 1'b1;
            if (tx_drop_event)
                tx_drop_q <= 1'b1;

            if (tx_start && (tx_count_next == 5'd0))
                tx_empty_event_q <= 1'b1;
        end
    end

    // Transmit FIFO and byte serializer. A new byte is loaded only when the
    // previous stop bit has completed, so the line always has 8N1 framing.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            tx_read_ptr_q  <= 4'b0;
            tx_write_ptr_q <= 4'b0;
            tx_count_q     <= 5'b0;
            tx_state_q     <= TX_IDLE;
            tx_shift_q     <= 10'h3FF;
            tx_bit_index_q <= 4'b0;
            tx_baud_count_q <= 16'b0;
            uart_txd_q     <= 1'b1;
        end else begin
            if (tx_push) begin
                tx_fifo_q[tx_write_ptr_q] <= pwdata[7:0];
                tx_write_ptr_q <= tx_write_ptr_q + 1'b1;
            end
            tx_count_q <= tx_count_next;

            case (tx_state_q)
                TX_IDLE: begin
                    uart_txd_q      <= 1'b1;
                    tx_baud_count_q <= 16'b0;
                    tx_bit_index_q  <= 4'b0;
                    if (tx_start) begin
                        // Shift right produces start, data[7:0], then stop.
                        tx_shift_q      <= {1'b1, tx_fifo_q[tx_read_ptr_q],
                                            1'b0};
                        tx_read_ptr_q   <= tx_read_ptr_q + 1'b1;
                        tx_state_q      <= TX_SEND;
                        tx_baud_count_q <= 16'b0;
                        uart_txd_q      <= 1'b0;
                    end
                end

                TX_SEND: begin
                    if (tx_bit_boundary) begin
                        tx_baud_count_q <= 16'b0;
                        if (tx_bit_index_q == 4'd9) begin
                            tx_state_q <= TX_IDLE;
                            uart_txd_q <= 1'b1;
                        end else begin
                            tx_shift_q     <= {1'b1, tx_shift_q[9:1]};
                            tx_bit_index_q <= tx_bit_index_q + 1'b1;
                            uart_txd_q     <= tx_shift_q[1];
                        end
                    end else begin
                        tx_baud_count_q <= tx_baud_count_q + 16'd1;
                    end
                end

                default: tx_state_q <= TX_IDLE;
            endcase

            if (!(control_q[0] && control_q[1])) begin
                tx_state_q      <= TX_IDLE;
                tx_baud_count_q <= 16'b0;
                uart_txd_q      <= 1'b1;
            end
        end
    end

    // Receive synchronizer and start/data/stop sampler.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            rx_meta_q          <= 1'b1;
            rx_sync_q          <= 1'b1;
            rx_sync_previous_q <= 1'b1;
            rx_state_q         <= RX_IDLE;
            rx_bit_index_q     <= 4'b0;
            rx_baud_count_q    <= 16'b0;
            rx_shift_q         <= 8'b0;
        end else begin
            rx_meta_q          <= uart_rxd;
            rx_sync_q          <= rx_meta_q;
            rx_sync_previous_q <= rx_sync_q;

            if (!rx_enabled) begin
                rx_state_q      <= RX_IDLE;
                rx_bit_index_q  <= 4'b0;
                rx_baud_count_q <= 16'b0;
            end else begin
                case (rx_state_q)
                    RX_IDLE: begin
                        rx_bit_index_q  <= 4'b0;
                        rx_baud_count_q <= 16'b0;
                        if (rx_fall_edge)
                            rx_state_q <= RX_START;
                    end

                    RX_START: begin
                        if (rx_half_boundary) begin
                            rx_baud_count_q <= 16'b0;
                            if (!rx_sync_q) begin
                                rx_state_q     <= RX_DATA;
                                rx_bit_index_q <= 4'b0;
                            end else begin
                                rx_state_q <= RX_IDLE;
                            end
                        end else begin
                            rx_baud_count_q <= rx_baud_count_q + 16'd1;
                        end
                    end

                    RX_DATA: begin
                        if (rx_data_sample) begin
                            rx_shift_q[rx_bit_index_q[2:0]] <= rx_sync_q;
                            rx_baud_count_q <= 16'b0;
                            if (rx_bit_index_q == 4'd7)
                                rx_state_q <= RX_STOP;
                            else
                                rx_bit_index_q <= rx_bit_index_q + 1'b1;
                        end else begin
                            rx_baud_count_q <= rx_baud_count_q + 16'd1;
                        end
                    end

                    RX_STOP: begin
                        if (rx_stop_sample) begin
                            rx_state_q      <= RX_IDLE;
                            rx_bit_index_q  <= 4'b0;
                            rx_baud_count_q <= 16'b0;
                        end else begin
                            rx_baud_count_q <= rx_baud_count_q + 16'd1;
                        end
                    end

                    default: rx_state_q <= RX_IDLE;
                endcase
            end
        end
    end

    // RX FIFO writes occur when a valid stop bit completes. The read side pops
    // on an APB DATA read, so a simultaneous push/pop keeps the count exact.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            rx_read_ptr_q  <= 4'b0;
            rx_write_ptr_q <= 4'b0;
            rx_count_q     <= 5'b0;
        end else begin
            if (rx_push) begin
                rx_fifo_q[rx_write_ptr_q] <= rx_shift_q;
                rx_write_ptr_q <= rx_write_ptr_q + 1'b1;
            end
            if (rx_apb_pop)
                rx_read_ptr_q <= rx_read_ptr_q + 1'b1;
            rx_count_q <= rx_count_next;
        end
    end
endmodule
