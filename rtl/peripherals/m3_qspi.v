`timescale 1ns/1ps

// AHB-Lite/AXI4 single/dual/quad SPI controller with indirect byte FIFOs.
// CONTROL[24] enables conventional 4-wire SPI: IO0 is MOSI and IO1 is MISO.
// CONTROL[25] selects W25Q-compatible multi-lane bit ordering: IO3/IO1 carry
// the most-significant bit in quad/dual phases instead of IO0.
//
// COMMAND captures one complete transaction configuration and preloads a
// private byte buffer from the TX FIFO before chip select is asserted. This
// makes configuration and FIFO errors visible without a partial wire transfer.
// The serial engine uses explicit setup, active-half, and idle-half states so
// CLOCK_DIV is the number of system clocks in each SCLK half-period.
module m3_qspi #(
    parameter USE_AHB = 0
) (
    input  wire        clk,
    input  wire        reset_n,

    input  wire [0:0]  s_axi_awid,
    input  wire [31:0] s_axi_awaddr,
    input  wire [3:0]  s_axi_awlen,
    input  wire [2:0]  s_axi_awsize,
    input  wire [1:0]  s_axi_awburst,
    input  wire [2:0]  s_axi_awprot,
    input  wire        s_axi_awvalid,
    output wire        s_axi_awready,
    input  wire [31:0] s_axi_wdata,
    input  wire [3:0]  s_axi_wstrb,
    input  wire        s_axi_wlast,
    input  wire        s_axi_wvalid,
    output wire        s_axi_wready,
    output wire [0:0]  s_axi_bid,
    output wire [1:0]  s_axi_bresp,
    output wire        s_axi_bvalid,
    input  wire        s_axi_bready,

    input  wire [0:0]  s_axi_arid,
    input  wire [31:0] s_axi_araddr,
    input  wire [3:0]  s_axi_arlen,
    input  wire [2:0]  s_axi_arsize,
    input  wire [1:0]  s_axi_arburst,
    input  wire [2:0]  s_axi_arprot,
    input  wire        s_axi_arvalid,
    output wire        s_axi_arready,
    output wire [0:0]  s_axi_rid,
    output wire [31:0] s_axi_rdata,
    output wire [1:0]  s_axi_rresp,
    output wire        s_axi_rlast,
    output wire        s_axi_rvalid,
    input  wire        s_axi_rready,

    input  wire [31:0] s_ahb_haddr,
    input  wire [2:0]  s_ahb_hsize,
    input  wire [1:0]  s_ahb_htrans,
    input  wire        s_ahb_hwrite,
    input  wire [3:0]  s_ahb_hprot,
    input  wire [31:0] s_ahb_hwdata,
    input  wire [3:0]  s_ahb_hstrb,
    input  wire        s_ahb_hready,
    output wire        s_ahb_hreadyout,
    output wire        s_ahb_hresp,
    output wire [31:0] s_ahb_hrdata,

    output wire        spi_sclk,
    output wire        spi_cs_n,
    output wire [3:0]  spi_io_out,
    output wire [3:0]  spi_io_oe,
    input  wire [3:0]  spi_io_in,
    output wire        qspi_irq,

    // Shared W25Q64 execute-in-place engine control/status.
    input  wire        shared_flash_busy,
    input  wire        flash_busy,
    input  wire        flash_error,
    input  wire [7:0]  flash_status_sr1,
    input  wire [31:0] flash_jedec_id,
    input  wire        flash_quad_enabled,
    input  wire [31:0] flash_debug_program_data,
    input  wire [23:0] flash_debug_program_address,
    input  wire [3:0]  flash_debug_program_wstrb,
    input  wire [31:0] flash_debug_program_wire_data,
    output reg         flash_erase_req,
    output reg  [2:0]  flash_erase_command,
    output reg  [23:0] flash_erase_address,
    output reg         flash_id_req,
    output reg         flash_quad_enable_req,
    output reg         flash_wren_req,
    output reg         flash_reset_req,
    output reg         flash_xip_mode,
    output wire        flash_error_clear,
    output wire        indirect_busy
);
    localparam [11:0] REG_CONTROL    = 12'h000;
    localparam [11:0] REG_STATUS     = 12'h004;
    localparam [11:0] REG_CLOCK_DIV  = 12'h008;
    localparam [11:0] REG_COMMAND    = 12'h00C;
    localparam [11:0] REG_ADDRESS    = 12'h010;
    localparam [11:0] REG_LENGTH     = 12'h014;
    localparam [11:0] REG_TX_DATA    = 12'h018;
    localparam [11:0] REG_RX_DATA    = 12'h01C;
    localparam [11:0] REG_IRQ_ENABLE = 12'h020;
    localparam [11:0] REG_IRQ_STATUS = 12'h024;
    localparam [11:0] REG_FLASH_CONTROL = 12'h028;
    localparam [11:0] REG_FLASH_STATUS  = 12'h02C;
    localparam [11:0] REG_FLASH_ID      = 12'h030;
    localparam [11:0] REG_FLASH_DEBUG_DATA = 12'h034;
    localparam [11:0] REG_FLASH_DEBUG_ADDR = 12'h038;
    localparam [11:0] REG_FLASH_DEBUG_WIRE = 12'h03C;
    localparam [11:0] REG_XIP_MODE       = 12'h040;

    localparam [3:0] ST_IDLE  = 4'd0;
    localparam [3:0] ST_LOAD  = 4'd1;
    localparam [3:0] ST_START = 4'd2;
    localparam [3:0] ST_SETUP = 4'd3;
    localparam [3:0] ST_LEAD  = 4'd4;
    localparam [3:0] ST_TRAIL = 4'd5;

    localparam [1:0] PH_COMMAND = 2'd0;
    localparam [1:0] PH_ADDRESS = 2'd1;
    localparam [1:0] PH_DUMMY   = 2'd2;
    localparam [1:0] PH_DATA    = 2'd3;

    localparam [1:0] LANES_1 = 2'd0;
    localparam [1:0] LANES_2 = 2'd1;
    localparam [1:0] LANES_4 = 2'd2;

    wire        reg_req;
    wire        reg_we;
    wire [31:0] reg_addr;
    wire [31:0] reg_wdata;
    wire [3:0]  reg_wstrb;
    reg  [31:0] reg_rdata;
    wire        reg_ready;
    wire        reg_error;

    wire [11:0] register_offset = reg_addr[11:0];
    wire        address_aligned = (register_offset[1:0] == 2'b00);
    wire        valid_register =
        (register_offset == REG_CONTROL) ||
        (register_offset == REG_STATUS) ||
        (register_offset == REG_CLOCK_DIV) ||
        (register_offset == REG_COMMAND) ||
        (register_offset == REG_ADDRESS) ||
        (register_offset == REG_LENGTH) ||
        (register_offset == REG_TX_DATA) ||
        (register_offset == REG_RX_DATA) ||
        (register_offset == REG_IRQ_ENABLE) ||
        (register_offset == REG_IRQ_STATUS) ||
        (register_offset == REG_FLASH_CONTROL) ||
        (register_offset == REG_FLASH_STATUS) ||
        (register_offset == REG_FLASH_ID) ||
        (register_offset == REG_FLASH_DEBUG_DATA) ||
        (register_offset == REG_FLASH_DEBUG_ADDR) ||
        (register_offset == REG_FLASH_DEBUG_WIRE) ||
        (register_offset == REG_XIP_MODE);
    wire        register_write = reg_req && reg_ready && reg_we;
    wire        register_read  = reg_req && reg_ready && !reg_we;
    wire [31:0] write_mask = {
        {8{reg_wstrb[3]}},
        {8{reg_wstrb[2]}},
        {8{reg_wstrb[1]}},
        {8{reg_wstrb[0]}}
    };

    reg [31:0] control_q;
    reg [31:0] clock_div_q;
    reg [31:0] command_fields_q;
    reg [31:0] address_q;
    reg [31:0] length_q;
    reg [1:0]  irq_enable_q;

    reg        done_status_q;
    reg        command_error_status_q;
    reg [1:0]  irq_status_q;
    reg        done_event_q;
    reg        command_error_event_q;

    reg [7:0]  tx_fifo_q [0:15];
    reg [7:0]  rx_fifo_q [0:15];
    reg [3:0]  tx_read_ptr_q;
    reg [3:0]  tx_write_ptr_q;
    reg [4:0]  tx_count_q;
    reg [3:0]  rx_read_ptr_q;
    reg [3:0]  rx_write_ptr_q;
    reg [4:0]  rx_count_q;

    reg [3:0]  state_q;
    reg        busy_q;
    reg        launch_event_q;
    reg [31:0] active_command_q;
    reg [31:0] active_address_q;
    reg [4:0]  active_length_q;
    reg [2:0]  active_address_bytes_q;
    reg        active_flash_lane_order_q;
    reg [7:0]  tx_buffer_q [0:15];
    reg [3:0]  copy_index_q;

    reg [1:0]  phase_q;
    reg [3:0]  phase_index_q;
    reg [2:0]  bit_cycle_q;
    reg [7:0]  dummy_index_q;
    reg [7:0]  tx_shift_q;
    reg [31:0] address_shift_q;
    reg [7:0]  rx_accum_q;
    reg        last_sample_q;
    reg [31:0] half_count_q;
    reg        sclk_q;
    reg        cs_n_q;
    reg [3:0]  spi_io_out_q;
    reg [3:0]  spi_io_oe_q;

    reg [1:0]  current_lanes;
    reg [2:0]  current_lane_shift;
    reg [3:0]  current_cycles_per_byte;
    reg [3:0]  current_lane_mask;
    reg        active_spi_4wire_q;

    reg [31:0] control_merged;
    reg [31:0] command_merged;
    reg [31:0] command_next;
    reg [31:0] clock_div_merged;
    reg [31:0] address_merged;
    reg [31:0] length_merged;
    reg [1:0]  irq_enable_merged;
    reg [2:0]  decoded_address_bytes;

    reg        command_start;
    wire       command_lanes_legal =
        (command_next[17:16] != 2'b11) &&
        (command_next[19:18] != 2'b11) &&
        (command_next[21:20] != 2'b11);
    wire       command_address_length_legal =
        (command_next[4:2] <= 3'd4);
    wire       command_4wire_legal =
        !control_q[24] ||
        ((command_next[17:16] == LANES_1) &&
         (command_next[19:18] == LANES_1) &&
         (command_next[21:20] == LANES_1));
    wire       command_length_legal =
        (length_q >= 32'd1) && (length_q <= 32'd16);
    wire       command_tx_room =
        command_next[1] ||
        ({1'b0, tx_count_q} >= {1'b0, length_q[4:0]});
    wire [4:0] rx_capacity = 5'd16 - rx_count_q;
    wire       command_rx_room =
        !command_next[1] ||
        ({1'b0, rx_capacity} >= {1'b0, length_q[4:0]});
    wire       command_valid =
        control_q[0] && !busy_q && command_lanes_legal &&
        command_address_length_legal &&
        command_4wire_legal &&
        command_length_legal && command_tx_room && command_rx_room &&
        !shared_flash_busy;
    wire       active_read_data = active_command_q[1];
    // Include the launch event so ownership is claimed immediately after the
    // accepted COMMAND write, before the serial FSM enters ST_LOAD.
    assign     indirect_busy = busy_q || launch_event_q;
    assign     flash_error_clear =
        register_write && (register_offset == REG_FLASH_STATUS) &&
        reg_wstrb[0] && reg_wdata[1];

    wire       tx_empty = (tx_count_q == 5'd0);
    wire       tx_full  = (tx_count_q == 5'd16);
    wire       rx_empty = (rx_count_q == 5'd0);
    wire       rx_full  = (rx_count_q == 5'd16);
    wire       tx_push =
        register_write && (register_offset == REG_TX_DATA) &&
        reg_wstrb[0] && !tx_full;
    wire       tx_load_pop =
        (state_q == ST_LOAD) && !active_read_data;
    wire       rx_pop =
        register_read && (register_offset == REG_RX_DATA) && !rx_empty;
    wire [4:0] tx_count_next =
        tx_count_q + (tx_push ? 5'd1 : 5'd0) -
        (tx_load_pop ? 5'd1 : 5'd0);

    wire [31:0] status_value = {
        6'b0,
        control_q[25],
        control_q[24],
        control_q[23:16],
        rx_count_q[3:0],
        tx_count_q[3:0],
        1'b0,
        command_error_status_q,
        rx_full,
        rx_empty,
        tx_full,
        tx_empty,
        done_status_q,
        busy_q
    };

    wire [31:0] half_div_value =
        (clock_div_q == 32'd0) ? 32'd1 : clock_div_q;
    wire        half_boundary =
        (half_count_q + 32'd1) >= half_div_value;
    wire        active_cpol = active_command_q[23];
    wire        active_cpha = active_command_q[22];
    wire [7:0]  active_dummy_cycles = active_command_q[31:24];
    wire        serial_active =
        (state_q == ST_SETUP) ||
        (state_q == ST_LEAD) ||
        (state_q == ST_TRAIL);
    wire        capture_event =
        serial_active && half_boundary &&
        ((!active_cpha &&
          ((state_q == ST_SETUP) || (state_q == ST_TRAIL))) ||
         (active_cpha && (state_q == ST_LEAD)));
    wire        advance_event =
        serial_active && half_boundary &&
        ((!active_cpha && (state_q == ST_LEAD)) ||
         (active_cpha && (state_q == ST_TRAIL)));
    wire        byte_cycle_complete =
        (bit_cycle_q == (current_cycles_per_byte - 3'd1));
    wire        data_final_advance =
        advance_event && (phase_q == PH_DATA) &&
        byte_cycle_complete &&
        (phase_index_q == (active_length_q[3:0] - 4'd1));
    wire        data_final_capture =
        capture_event && (phase_q == PH_DATA) &&
        byte_cycle_complete &&
        (phase_index_q == (active_length_q[3:0] - 4'd1));
    wire        data_byte_capture_complete =
        capture_event && (phase_q == PH_DATA) &&
        byte_cycle_complete;
    wire        rx_push_event =
        data_byte_capture_complete && active_read_data &&
        (!rx_full || rx_pop);
    reg  [7:0]  rx_accum_shifted;
    reg  [3:0]  rx_input_bits;
    wire [7:0]  rx_accum_next = rx_accum_shifted |
                                {4'b0, rx_input_bits};
    wire [4:0]  rx_count_next =
        rx_count_q + (rx_push_event ? 5'd1 : 5'd0) -
        (rx_pop ? 5'd1 : 5'd0);

    reg [1:0]  next_phase;
    reg [3:0]  next_phase_index;
    reg [2:0]  next_bit_cycle;
    reg [7:0]  next_dummy_index;
    reg [7:0]  next_tx_shift;
    reg [31:0] next_address_shift;
    reg [7:0]  next_rx_accum;
    reg [31:0] active_first_address_shift;
    wire [7:0] rx_head = rx_fifo_q[rx_read_ptr_q];
    wire [7:0] tx_buffer_first = tx_buffer_q[0];
    wire [7:0] tx_buffer_following =
        tx_buffer_q[phase_index_q + 4'd1];

    assign reg_ready = reg_req && address_aligned && valid_register;
    assign reg_error = reg_req && (!address_aligned || !valid_register);
    assign spi_sclk = sclk_q;
    assign spi_cs_n = cs_n_q;
    assign spi_io_out = spi_io_out_q;
    assign spi_io_oe = spi_io_oe_q;
    assign qspi_irq = |(irq_enable_q & irq_status_q);

    always @* begin
        control_merged = (control_q & ~write_mask) |
                         (reg_wdata & write_mask);
        command_merged =
            (command_fields_q & ~write_mask) |
            (reg_wdata & write_mask);
        command_start = command_merged[0];
        command_next = {command_merged[31:1], 1'b0};
        case (command_next[4:2])
            3'd0: decoded_address_bytes = 3'd4;
            3'd1: decoded_address_bytes = 3'd3;
            3'd2: decoded_address_bytes = 3'd2;
            3'd3: decoded_address_bytes = 3'd1;
            default: decoded_address_bytes = 3'd0;
        endcase
        clock_div_merged =
            (clock_div_q & ~write_mask) | (reg_wdata & write_mask);
        address_merged =
            (address_q & ~write_mask) | (reg_wdata & write_mask);
        length_merged =
            (length_q & ~write_mask) | (reg_wdata & write_mask);
        irq_enable_merged =
            (irq_enable_q & ~reg_wstrb[0]) |
            (reg_wdata[1:0] & {2{reg_wstrb[0]}});
    end

    // The lane mapping makes IO0 the first serial bit and each increasing IO
    // number the next less-significant bit in the same SCLK cycle.
    always @* begin
        case (phase_q)
            PH_COMMAND: current_lanes = active_command_q[17:16];
            PH_ADDRESS: current_lanes = active_command_q[19:18];
            PH_DATA:    current_lanes = active_command_q[21:20];
            default:    current_lanes = LANES_1;
        endcase

        case (current_lanes)
            LANES_1: begin
                current_lane_shift      = 3'd1;
                current_cycles_per_byte = 4'd8;
                current_lane_mask       = 4'b0001;
            end
            LANES_2: begin
                current_lane_shift      = 3'd2;
                current_cycles_per_byte = 4'd4;
                current_lane_mask       = 4'b0011;
            end
            default: begin
                current_lane_shift      = 3'd4;
                current_cycles_per_byte = 4'd2;
                current_lane_mask       = 4'b1111;
            end
        endcase

        case (current_lane_shift)
            3'd1: rx_accum_shifted = {rx_accum_q[6:0], 1'b0};
            3'd2: rx_accum_shifted = {rx_accum_q[5:0], 2'b0};
            default: rx_accum_shifted = {rx_accum_q[3:0], 4'b0};
        endcase

        case (current_lanes)
            LANES_1:
                rx_input_bits = {
                    3'b0,
                    active_spi_4wire_q ? spi_io_in[1] : spi_io_in[0]
                };
            LANES_2:
                rx_input_bits = active_flash_lane_order_q ?
                    {2'b0, spi_io_in[1], spi_io_in[0]} :
                    {2'b0, spi_io_in[0], spi_io_in[1]};
            default:
                rx_input_bits = active_flash_lane_order_q ?
                    {spi_io_in[3], spi_io_in[2],
                     spi_io_in[1], spi_io_in[0]} :
                    {spi_io_in[0], spi_io_in[1],
                     spi_io_in[2], spi_io_in[3]};
        endcase
    end

    // Serial data and direction are held while SCLK moves. Dummy and read-data
    // phases release every lane so the external device owns the bus.
    always @* begin
        spi_io_out_q = 4'b0;
        spi_io_oe_q  = 4'b0;

        if (serial_active && active_spi_4wire_q) begin
            spi_io_oe_q = 4'b0001;
            spi_io_out_q = {3'b0, tx_shift_q[7]};
        end else if (serial_active &&
            ((phase_q == PH_COMMAND) ||
             (phase_q == PH_ADDRESS) ||
             ((phase_q == PH_DATA) && !active_read_data))) begin
            spi_io_oe_q = current_lane_mask;
            case (current_lanes)
                LANES_1:
                    spi_io_out_q = {3'b0, tx_shift_q[7]};
                LANES_2:
                    spi_io_out_q = active_flash_lane_order_q ?
                        {2'b0, tx_shift_q[7], tx_shift_q[6]} :
                        {2'b0, tx_shift_q[6], tx_shift_q[7]};
                default:
                    spi_io_out_q = active_flash_lane_order_q ?
                        {tx_shift_q[7], tx_shift_q[6],
                         tx_shift_q[5], tx_shift_q[4]} :
                        {tx_shift_q[4], tx_shift_q[5],
                         tx_shift_q[6], tx_shift_q[7]};
            endcase
        end
    end

    always @* begin
        case (active_address_bytes_q)
            3'd1: active_first_address_shift =
                {active_address_q[7:0], 24'b0};
            3'd2: active_first_address_shift =
                {active_address_q[15:0], 16'b0};
            3'd3: active_first_address_shift =
                {active_address_q[23:0], 8'b0};
            3'd4: active_first_address_shift = active_address_q;
            default: active_first_address_shift = 32'b0;
        endcase
    end

    always @* begin
        reg_rdata = 32'b0;
        if (address_aligned) begin
            case (register_offset)
                    REG_CONTROL:
                    reg_rdata = control_q;
                REG_STATUS:
                    reg_rdata = status_value;
                REG_CLOCK_DIV:
                    reg_rdata = clock_div_q;
                REG_COMMAND:
                    reg_rdata = command_fields_q;
                REG_ADDRESS:
                    reg_rdata = address_q;
                REG_LENGTH:
                    reg_rdata = length_q;
                REG_TX_DATA:
                    reg_rdata = 32'b0;
                REG_RX_DATA:
                    reg_rdata = rx_empty ? 32'b0 :
                                {24'b0, rx_head};
                REG_IRQ_ENABLE:
                    reg_rdata = {30'b0, irq_enable_q};
                REG_IRQ_STATUS:
                    reg_rdata = {30'b0, irq_status_q};
                REG_FLASH_CONTROL:
                    reg_rdata = 32'b0;
                REG_FLASH_STATUS:
                    reg_rdata = {
                        15'b0,
                        (flash_jedec_id != 32'b0),
                        flash_status_sr1,
                        5'b0,
                        flash_quad_enabled,
                        flash_error,
                        flash_busy
                    };
                REG_FLASH_ID:
                    reg_rdata = flash_jedec_id;
                REG_FLASH_DEBUG_DATA:
                    reg_rdata = flash_debug_program_data;
                REG_FLASH_DEBUG_ADDR:
                    reg_rdata = {
                        4'b0,
                        flash_debug_program_wstrb,
                        flash_debug_program_address
                    };
                REG_FLASH_DEBUG_WIRE:
                    reg_rdata = flash_debug_program_wire_data;
                REG_XIP_MODE:
                    reg_rdata = {31'b0, flash_xip_mode};
                default:
                    reg_rdata = 32'b0;
            endcase
        end
    end

    always @* begin
        next_phase         = phase_q;
        next_phase_index   = phase_index_q;
        next_bit_cycle     = bit_cycle_q;
        next_dummy_index   = dummy_index_q;
        next_tx_shift      = tx_shift_q;
        next_address_shift = address_shift_q;
        next_rx_accum      = rx_accum_q;

        if (advance_event) begin
            if (phase_q == PH_DUMMY) begin
                if (dummy_index_q == (active_dummy_cycles - 8'd1)) begin
                    next_phase       = PH_DATA;
                    next_phase_index = 4'd0;
                    next_bit_cycle   = 3'd0;
                    next_dummy_index = 8'd0;
                    next_rx_accum    = 8'd0;
                    if (!active_read_data)
                        next_tx_shift = tx_buffer_first;
                end else begin
                    next_dummy_index = dummy_index_q + 8'd1;
                end
            end else begin
                if (!active_read_data || (phase_q != PH_DATA))
                    next_tx_shift =
                        tx_shift_q << current_lane_shift;

                if (byte_cycle_complete) begin
                    next_bit_cycle = 3'd0;
                    case (phase_q)
                        PH_COMMAND: begin
                            if (active_address_bytes_q == 3'd0) begin
                                if (active_dummy_cycles == 8'd0) begin
                                    next_phase       = PH_DATA;
                                    next_phase_index = 4'd0;
                                    next_rx_accum    = 8'd0;
                                    if (!active_read_data)
                                        next_tx_shift = tx_buffer_first;
                                end else begin
                                    next_phase       = PH_DUMMY;
                                    next_phase_index = 4'd0;
                                    next_dummy_index = 8'd0;
                                    next_rx_accum    = 8'd0;
                                end
                            end else begin
                                next_phase       = PH_ADDRESS;
                                next_phase_index = 4'd0;
                                next_tx_shift    = address_shift_q[31:24];
                            end
                        end
                        PH_ADDRESS: begin
                            if (phase_index_q ==
                                ({1'b0, active_address_bytes_q} - 4'd1)) begin
                                if (active_dummy_cycles == 8'd0) begin
                                    next_phase       = PH_DATA;
                                    next_phase_index = 4'd0;
                                    next_rx_accum    = 8'd0;
                                    if (!active_read_data)
                                        next_tx_shift = tx_buffer_first;
                                end else begin
                                    next_phase       = PH_DUMMY;
                                    next_phase_index = 4'd0;
                                    next_dummy_index = 8'd0;
                                    next_rx_accum    = 8'd0;
                                end
                            end else begin
                                next_phase_index = phase_index_q + 4'd1;
                                next_tx_shift    =
                                    address_shift_q[23:16];
                                next_address_shift =
                                    {address_shift_q[23:0], 8'b0};
                            end
                        end
                        PH_DATA: begin
                            if (phase_index_q !=
                                (active_length_q[3:0] - 4'd1)) begin
                                next_phase_index = phase_index_q + 4'd1;
                                next_rx_accum = 8'd0;
                                if (!active_read_data)
                                    next_tx_shift =
                                        tx_buffer_following;
                            end
                        end
                        default: begin
                        end
                    endcase
                end else begin
                    next_bit_cycle = bit_cycle_q + 3'd1;
                end
            end
        end
    end

    // Configuration, command snapshot, and command-error detection. A command
    // is not launched unless all required TX bytes and legal lane widths exist.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            control_q              <= 32'b0;
            clock_div_q            <= 32'b0;
            command_fields_q       <= 32'b0;
            address_q              <= 32'b0;
            length_q               <= 32'b0;
            irq_enable_q           <= 2'b0;
            launch_event_q         <= 1'b0;
            command_error_event_q  <= 1'b0;
            active_command_q       <= 32'b0;
            active_address_q       <= 32'b0;
            active_length_q        <= 5'b0;
            active_address_bytes_q <= 3'd4;
            active_flash_lane_order_q <= 1'b0;
            active_spi_4wire_q     <= 1'b0;
            flash_erase_req        <= 1'b0;
            flash_erase_command    <= 3'b0;
            flash_erase_address    <= 24'b0;
            flash_id_req           <= 1'b0;
            flash_quad_enable_req  <= 1'b0;
            flash_wren_req         <= 1'b0;
            flash_reset_req        <= 1'b0;
            flash_xip_mode         <= 1'b1;
        end else begin
            launch_event_q        <= 1'b0;
            command_error_event_q <= 1'b0;
            flash_erase_req       <= 1'b0;
            flash_id_req          <= 1'b0;
            flash_quad_enable_req <= 1'b0;
            flash_wren_req        <= 1'b0;
            flash_reset_req       <= 1'b0;

            if (register_write) begin
                case (register_offset)
                    REG_CONTROL:
                        control_q <= control_merged &
                                     32'h0303_0001;

                    REG_CLOCK_DIV:
                        clock_div_q <= clock_div_merged;

                    REG_COMMAND: begin
                        command_fields_q <= command_next;
                        if (command_start) begin
                            if (command_valid) begin
                                active_command_q <= command_next;
                                active_address_q <= address_q;
                                active_length_q  <= length_q[4:0];
                                active_address_bytes_q <=
                                    decoded_address_bytes;
                                active_flash_lane_order_q <=
                                    control_q[25];
                                active_spi_4wire_q <= control_q[24];
                                launch_event_q   <= 1'b1;
                            end else begin
                                command_error_event_q <= 1'b1;
                            end
                        end
                    end

                    REG_ADDRESS:
                        address_q <= address_merged;

                    REG_LENGTH:
                        length_q <= length_merged;

                    REG_IRQ_ENABLE:
                        irq_enable_q <= irq_enable_merged;

                    REG_FLASH_CONTROL: begin
                        if (reg_wstrb[3] && reg_wdata[31] &&
                            !flash_busy) begin
                            case (reg_wdata[3:0])
                                3'd1, 3'd2, 3'd3, 3'd4: begin
                                    flash_erase_req     <= 1'b1;
                                    flash_erase_command <= reg_wdata[2:0];
                                    flash_erase_address <= address_q[23:0];
                                end
                                3'd5: flash_id_req <= 1'b1;
                                3'd6: flash_quad_enable_req <= 1'b1;
                                3'd7: flash_wren_req <= 1'b1;
                                4'd8: flash_reset_req <= 1'b1;
                                default: begin
                                end
                            endcase
                        end
                    end

                    REG_XIP_MODE: begin
                        if (reg_wstrb[0])
                            flash_xip_mode <= reg_wdata[0];
                    end

                    default: begin
                    end
                endcase
            end
        end
    end

    // DONE and COMMAND_ERROR are sticky in both STATUS and IRQ_STATUS. Events
    // win over simultaneous software clears, matching the usual W1C contract.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            done_status_q         <= 1'b0;
            command_error_status_q <= 1'b0;
            irq_status_q          <= 2'b0;
        end else begin
            done_status_q <=
                (done_status_q &
                 !(register_write && (register_offset == REG_STATUS) &&
                   reg_wstrb[0] && reg_wdata[1])) ||
                done_event_q;
            command_error_status_q <=
                (command_error_status_q &
                 !(register_write && (register_offset == REG_STATUS) &&
                   reg_wstrb[0] && reg_wdata[6])) ||
                command_error_event_q;
            irq_status_q <=
                (irq_status_q &
                 ~((register_write &&
                    (register_offset == REG_IRQ_STATUS) &&
                    reg_wstrb[0]) ?
                   reg_wdata[1:0] : 2'b0)) |
                {command_error_event_q, done_event_q};
        end
    end

    // TX writes are accepted only when the FIFO is not full. RX reads pop only
    // a present byte, while an empty read remains a deterministic zero.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            tx_read_ptr_q  <= 4'b0;
            tx_write_ptr_q <= 4'b0;
            tx_count_q     <= 5'b0;
        end else begin
            if (tx_push) begin
                tx_fifo_q[tx_write_ptr_q] <= reg_wdata[7:0];
                tx_write_ptr_q <= tx_write_ptr_q + 4'd1;
            end
            if (tx_load_pop)
                tx_read_ptr_q <= tx_read_ptr_q + 4'd1;
            tx_count_q <= tx_count_next;
        end
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            rx_read_ptr_q  <= 4'b0;
            rx_write_ptr_q <= 4'b0;
            rx_count_q     <= 5'b0;
        end else begin
            if (rx_push_event) begin
                rx_fifo_q[rx_write_ptr_q] <= rx_accum_next;
                rx_write_ptr_q <= rx_write_ptr_q + 4'd1;
            end
            if (rx_pop)
                rx_read_ptr_q <= rx_read_ptr_q + 4'd1;
            rx_count_q <= rx_count_next;
        end
    end

    // Transaction engine. ST_SETUP supplies the first data setup interval.
    // Each following ST_LEAD/ST_TRAIL pair is one SCLK period; the divider
    // applies independently to both half-period states.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state_q          <= ST_IDLE;
            busy_q           <= 1'b0;
            copy_index_q     <= 4'b0;
            phase_q          <= PH_COMMAND;
            phase_index_q    <= 4'b0;
            bit_cycle_q      <= 3'b0;
            dummy_index_q    <= 8'b0;
            tx_shift_q       <= 8'b0;
            address_shift_q  <= 32'b0;
            rx_accum_q       <= 8'b0;
            last_sample_q    <= 1'b0;
            half_count_q     <= 32'b0;
            sclk_q           <= 1'b0;
            cs_n_q           <= 1'b1;
            done_event_q     <= 1'b0;
        end else begin
            done_event_q <= 1'b0;

            case (state_q)
                ST_IDLE: begin
                    cs_n_q       <= 1'b1;
                    sclk_q       <= control_q[17];
                    half_count_q <= 32'b0;
                    if (launch_event_q) begin
                        busy_q       <= 1'b1;
                        copy_index_q <= 4'b0;
                        state_q      <= ST_LOAD;
                    end
                end

                ST_LOAD: begin
                    if (!active_read_data)
                        tx_buffer_q[copy_index_q] <=
                            tx_fifo_q[tx_read_ptr_q];
                    if (copy_index_q ==
                        (active_length_q[3:0] - 4'd1)) begin
                        copy_index_q <= 4'b0;
                        state_q      <= ST_START;
                    end else begin
                        copy_index_q <= copy_index_q + 4'd1;
                    end
                end

                ST_START: begin
                    cs_n_q          <= 1'b0;
                    sclk_q          <= active_cpol;
                    phase_q         <= PH_COMMAND;
                    phase_index_q   <= 4'd0;
                    bit_cycle_q     <= 3'd0;
                    dummy_index_q   <= 8'd0;
                    tx_shift_q      <= active_command_q[15:8];
                    address_shift_q <= active_first_address_shift;
                    rx_accum_q      <= 8'd0;
                    last_sample_q   <= 1'b0;
                    half_count_q    <= 32'b0;
                    state_q         <= ST_SETUP;
                end

                ST_SETUP: begin
                    if (half_boundary) begin
                        if (capture_event && active_read_data &&
                            (phase_q == PH_DATA))
                            rx_accum_q <= rx_accum_next;
                        half_count_q <= 32'b0;
                        sclk_q       <= ~active_cpol;
                        state_q      <= ST_LEAD;
                    end else begin
                        half_count_q <= half_count_q + 32'd1;
                    end
                end

                ST_LEAD: begin
                    if (half_boundary) begin
                        half_count_q <= 32'b0;
                        sclk_q       <= active_cpol;
                        if (active_cpha) begin
                            if (capture_event && active_read_data &&
                                (phase_q == PH_DATA))
                                rx_accum_q <= rx_accum_next;
                            last_sample_q <= data_final_capture;
                            state_q <= ST_TRAIL;
                        end else begin
                            phase_q       <= next_phase;
                            phase_index_q <= next_phase_index;
                            bit_cycle_q   <= next_bit_cycle;
                            dummy_index_q <= next_dummy_index;
                            tx_shift_q    <= next_tx_shift;
                            address_shift_q <= next_address_shift;
                            rx_accum_q    <= next_rx_accum;

                            if (data_final_advance) begin
                                cs_n_q       <= 1'b1;
                                sclk_q       <= active_cpol;
                                busy_q       <= 1'b0;
                                done_event_q <= 1'b1;
                                state_q      <= ST_IDLE;
                            end else begin
                                state_q <= ST_TRAIL;
                            end
                        end
                    end else begin
                        half_count_q <= half_count_q + 32'd1;
                    end
                end

                ST_TRAIL: begin
                    if (half_boundary) begin
                        half_count_q <= 32'b0;
                        if (active_cpha) begin
                            if (last_sample_q) begin
                                cs_n_q       <= 1'b1;
                                sclk_q       <= active_cpol;
                                busy_q       <= 1'b0;
                                done_event_q <= 1'b1;
                                state_q      <= ST_IDLE;
                            end else begin
                                phase_q       <= next_phase;
                                phase_index_q <= next_phase_index;
                                bit_cycle_q   <= next_bit_cycle;
                                dummy_index_q <= next_dummy_index;
                                tx_shift_q    <= next_tx_shift;
                                address_shift_q <= next_address_shift;
                                rx_accum_q    <= next_rx_accum;
                                sclk_q        <= ~active_cpol;
                                state_q       <= ST_LEAD;
                            end
                        end else begin
                            if (capture_event && active_read_data &&
                                (phase_q == PH_DATA))
                                rx_accum_q <= rx_accum_next;
                            sclk_q  <= ~active_cpol;
                            state_q <= ST_LEAD;
                        end
                    end else begin
                        half_count_q <= half_count_q + 32'd1;
                    end
                end

                default: state_q <= ST_IDLE;
            endcase
        end
    end

    generate
        if (USE_AHB) begin : g_ahb_register_slave
            m3_ahb_lite_register_slave ahb_register_slave (
                .clk(clk),
                .reset_n(reset_n),
                .s_ahb_haddr(s_ahb_haddr),
                .s_ahb_hsize(s_ahb_hsize),
                .s_ahb_htrans(s_ahb_htrans),
                .s_ahb_hwrite(s_ahb_hwrite),
                .s_ahb_hprot(s_ahb_hprot),
                .s_ahb_hwdata(s_ahb_hwdata),
                .s_ahb_hstrb(s_ahb_hstrb),
                .s_ahb_hready(s_ahb_hready),
                .s_ahb_hreadyout(s_ahb_hreadyout),
                .s_ahb_hresp(s_ahb_hresp),
                .s_ahb_hrdata(s_ahb_hrdata),
                .reg_req(reg_req),
                .reg_we(reg_we),
                .reg_addr(reg_addr),
                .reg_wdata(reg_wdata),
                .reg_wstrb(reg_wstrb),
                .reg_rdata(reg_rdata),
                .reg_ready(reg_ready),
                .reg_error(reg_error)
            );

            assign s_axi_awready = 1'b0;
            assign s_axi_wready  = 1'b0;
            assign s_axi_bid     = 1'b0;
            assign s_axi_bresp   = 2'b10;
            assign s_axi_bvalid  = 1'b0;
            assign s_axi_arready = 1'b0;
            assign s_axi_rid     = 1'b0;
            assign s_axi_rdata   = 32'b0;
            assign s_axi_rresp   = 2'b10;
            assign s_axi_rlast   = 1'b0;
            assign s_axi_rvalid  = 1'b0;
        end else begin : g_axi_register_slave
            m3_axi4_register_slave axi_register_slave (
                .clk(clk),
                .reset_n(reset_n),
                .s_axi_awid(s_axi_awid),
                .s_axi_awaddr(s_axi_awaddr),
                .s_axi_awlen(s_axi_awlen),
                .s_axi_awsize(s_axi_awsize),
                .s_axi_awburst(s_axi_awburst),
                .s_axi_awprot(s_axi_awprot),
                .s_axi_awvalid(s_axi_awvalid),
                .s_axi_awready(s_axi_awready),
                .s_axi_wdata(s_axi_wdata),
                .s_axi_wstrb(s_axi_wstrb),
                .s_axi_wlast(s_axi_wlast),
                .s_axi_wvalid(s_axi_wvalid),
                .s_axi_wready(s_axi_wready),
                .s_axi_bid(s_axi_bid),
                .s_axi_bresp(s_axi_bresp),
                .s_axi_bvalid(s_axi_bvalid),
                .s_axi_bready(s_axi_bready),
                .s_axi_arid(s_axi_arid),
                .s_axi_araddr(s_axi_araddr),
                .s_axi_arlen(s_axi_arlen),
                .s_axi_arsize(s_axi_arsize),
                .s_axi_arburst(s_axi_arburst),
                .s_axi_arprot(s_axi_arprot),
                .s_axi_arvalid(s_axi_arvalid),
                .s_axi_arready(s_axi_arready),
                .s_axi_rid(s_axi_rid),
                .s_axi_rdata(s_axi_rdata),
                .s_axi_rresp(s_axi_rresp),
                .s_axi_rlast(s_axi_rlast),
                .s_axi_rvalid(s_axi_rvalid),
                .s_axi_rready(s_axi_rready),
                .reg_req(reg_req),
                .reg_we(reg_we),
                .reg_addr(reg_addr),
                .reg_wdata(reg_wdata),
                .reg_wstrb(reg_wstrb),
                .reg_rdata(reg_rdata),
                .reg_ready(reg_ready),
                .reg_error(reg_error)
            );

            assign s_ahb_hreadyout = 1'b1;
            assign s_ahb_hresp     = 1'b0;
            assign s_ahb_hrdata    = 32'b0;
        end
    endgenerate
endmodule
