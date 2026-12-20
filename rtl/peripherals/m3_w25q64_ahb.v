`timescale 1ns/1ps

// Dedicated runtime-selectable 16-byte XIP line reader. dual_mode=1 issues
// stateless 3Bh Fast Read Dual Output (IO1/IO0, four clocks per byte);
// dual_mode=0 issues 03h Read Data (IO1, eight clocks per byte).
module m3_w25q64_line_reader #(
    parameter integer CLOCK_DIV = 7
) (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        start,
    input  wire        dual_mode,
    input  wire [23:0] address,
    output wire        spi_sclk,
    output wire        spi_cs_n,
    output wire [3:0]  spi_io_out,
    output wire [3:0]  spi_io_oe,
    input  wire [3:0]  spi_io_in,
    output reg         busy,
    output reg         done,
    output reg  [127:0] line_data
);
    localparam [2:0] F_IDLE   = 3'd0;
    localparam [2:0] F_ASSERT = 3'd1;
    localparam [2:0] F_LOW    = 3'd2;
    localparam [2:0] F_HIGH   = 3'd3;
    localparam [2:0] F_BYTE   = 3'd4;
    localparam [2:0] F_HOLD   = 3'd5;
    localparam [2:0] F_GAP    = 3'd6;

    reg [2:0]   state_q;
    reg [23:0]  address_q;
    reg [8:0]   byte_index_q;
    reg [2:0]   bit_index_q;
    reg [7:0]   tx_byte_q;
    reg [7:0]   rx_accum_q;
    reg [31:0]  half_count_q;
    reg         sclk_q;
    reg         cs_n_q;
    reg         dual_mode_q;

    wire half_boundary =
        (half_count_q + 32'd1) >= CLOCK_DIV;
    wire in_header = (byte_index_q < 9'd4);
    wire data_phase =
        dual_mode_q ? (byte_index_q >= 9'd5) :
                      (byte_index_q >= 9'd4);
    wire dual_data = dual_mode_q && data_phase;
    wire single_data = !dual_mode_q && data_phase;
    wire turnaround = !in_header;
    wire tx_bit = tx_byte_q[7 - bit_index_q[2:0]];
    wire [3:0] io_out =
        in_header ? {2'b11, 1'b0, tx_bit} :
                    {1'b1, 1'b1, 1'b0, 1'b0};
    // 03h/3Bh only use IO0/IO1 for data. Keep /WP and /HOLD deasserted for
    // the complete frame instead of relying on board pull-ups at turnaround.
    wire [3:0] io_oe =
        turnaround ? 4'b1100 :
                     {2'b11, 1'b0, 1'b1};

    assign spi_sclk   = sclk_q;
    assign spi_cs_n   = cs_n_q;
    assign spi_io_out = io_out;
    assign spi_io_oe  = io_oe;

    function [7:0] header_byte;
        input [8:0]  index;
        input [23:0] addr;
        input        use_dual;
        begin
            case (index)
                9'd0: header_byte = use_dual ? 8'h3B : 8'h03;
                9'd1: header_byte = addr[23:16];
                9'd2: header_byte = addr[15:8];
                9'd3: header_byte = addr[7:0];
                default: header_byte = 8'h00;
            endcase
        end
    endfunction

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state_q      <= F_IDLE;
            address_q    <= 24'h000000;
            byte_index_q <= 9'd0;
            bit_index_q  <= 3'd0;
            tx_byte_q    <= 8'h00;
            rx_accum_q   <= 8'h00;
            half_count_q <= 32'd0;
            sclk_q       <= 1'b0;
            cs_n_q       <= 1'b1;
            busy         <= 1'b0;
            done         <= 1'b0;
            line_data    <= 128'b0;
            dual_mode_q  <= 1'b1;
        end else begin
            done <= 1'b0;
            case (state_q)
                F_IDLE: begin
                    sclk_q       <= 1'b0;
                    cs_n_q       <= 1'b1;
                    half_count_q <= 32'd0;
                    busy         <= 1'b0;
                    if (start) begin
                        address_q    <= address;
                        dual_mode_q  <= dual_mode;
                        byte_index_q <= 9'd0;
                        bit_index_q  <= 3'd0;
                        tx_byte_q    <= dual_mode ? 8'h3B : 8'h03;
                        rx_accum_q   <= 8'h00;
                        line_data    <= 128'b0;
                        busy         <= 1'b1;
                        state_q      <= F_ASSERT;
                    end
                end

                F_ASSERT: begin
                    cs_n_q <= 1'b0;
                    sclk_q <= 1'b0;
                    if (half_boundary) begin
                        half_count_q <= 32'd0;
                        state_q <= F_LOW;
                    end else begin
                        half_count_q <= half_count_q + 32'd1;
                    end
                end

                F_LOW: begin
                    sclk_q <= 1'b0;
                    if (half_boundary) begin
                        half_count_q <= 32'd0;
                        sclk_q <= 1'b1;
                        if (dual_data) begin
                            rx_accum_q <= {
                                rx_accum_q[5:0],
                                spi_io_in[1], spi_io_in[0]
                            };
                        end else if (single_data) begin
                            rx_accum_q <= {
                                rx_accum_q[6:0], spi_io_in[1]
                            };
                        end
                        state_q <= F_HIGH;
                    end else begin
                        half_count_q <= half_count_q + 32'd1;
                    end
                end

                F_HIGH: begin
                    if (half_boundary) begin
                        half_count_q <= 32'd0;
                        sclk_q <= 1'b0;
                        if ((dual_data && (bit_index_q == 3'd3)) ||
                            (!dual_data && (bit_index_q == 3'd7))) begin
                            bit_index_q <= 3'd0;
                            state_q <= F_BYTE;
                        end else begin
                            bit_index_q <= bit_index_q + 3'd1;
                            state_q <= F_LOW;
                        end
                    end else begin
                        half_count_q <= half_count_q + 32'd1;
                    end
                end

                F_BYTE: begin
                    // F_BYTE consumes one system clock of the low half-period.
                    // Carry that count into F_LOW so SCLK has no stretched gap
                    // between bytes of the dual-output burst.
                    half_count_q <= 32'd1;
                    if (data_phase)
                        line_data <= {rx_accum_q, line_data[127:8]};
                    byte_index_q <= byte_index_q + 9'd1;
                    tx_byte_q <= header_byte(
                        byte_index_q + 9'd1, address_q, dual_mode_q
                    );
                    if (byte_index_q ==
                        (dual_mode_q ? 9'd20 : 9'd19)) begin
                        state_q <= F_HOLD;
                    end else begin
                        state_q <= F_LOW;
                    end
                end

                F_HOLD: begin
                    cs_n_q <= 1'b1;
                    sclk_q <= 1'b0;
                    if (half_boundary) begin
                        half_count_q <= 32'd0;
                        state_q <= F_GAP;
                    end else begin
                        half_count_q <= half_count_q + 32'd1;
                    end
                end

                F_GAP: begin
                    cs_n_q <= 1'b1;
                    if (half_boundary) begin
                        half_count_q <= 32'd0;
                        busy <= 1'b0;
                        done <= 1'b1;
                        state_q <= F_IDLE;
                    end else begin
                        half_count_q <= half_count_q + 32'd1;
                    end
                end

                default: state_q <= F_IDLE;
            endcase
        end
    end
endmodule

// AHB-Lite W25Q64 execute-in-place and programming engine.
//
// The CPU-visible window is placed at 0x0001_0000 and spans the complete
// 8 MiB W25Q64 capacity. Reads fetch one aligned 16-byte line and are
// buffered independently for the instruction and data AHB ports. Writes use
// the standard W25Q64 WREN + Page Program sequence. Erase commands are
// supplied by m3_qspi's control registers.
//
// Flash management uses standard SPI mode 0. Programming is deliberately
// performed with the single-lane 02h command. XIP line fills are handed to
// m3_w25q64_line_reader, which selects 03h or 3Bh at runtime.
module m3_w25q64_ahb #(
    parameter [31:0] XIP_BASE = 32'h0001_0000,
    parameter [31:0] XIP_SIZE = 32'h0080_0000,
    parameter integer CLOCK_DIV = 2
) (
    input  wire        clk,
    input  wire        reset_n,

    // Instruction-side AHB-Lite slave.
    input  wire [31:0] i_s_ahb_haddr,
    input  wire [2:0]  i_s_ahb_hsize,
    input  wire [1:0]  i_s_ahb_htrans,
    input  wire        i_s_ahb_hwrite,
    input  wire [3:0]  i_s_ahb_hprot,
    input  wire [31:0] i_s_ahb_hwdata,
    input  wire [3:0]  i_s_ahb_hstrb,
    input  wire        i_s_ahb_hready,
    output wire        i_s_ahb_hreadyout,
    output wire        i_s_ahb_hresp,
    output wire [31:0] i_s_ahb_hrdata,

    // Data/debug-side AHB-Lite slave.
    input  wire [31:0] d_s_ahb_haddr,
    input  wire [2:0]  d_s_ahb_hsize,
    input  wire [1:0]  d_s_ahb_htrans,
    input  wire        d_s_ahb_hwrite,
    input  wire [3:0]  d_s_ahb_hprot,
    input  wire [31:0] d_s_ahb_hwdata,
    input  wire [3:0]  d_s_ahb_hstrb,
    input  wire        d_s_ahb_hready,
    output wire        d_s_ahb_hreadyout,
    output wire        d_s_ahb_hresp,
    output wire [31:0] d_s_ahb_hrdata,

    // Shared QSPI pins.
    output wire        spi_sclk,
    output wire        spi_cs_n,
    output wire [3:0]  spi_io_out,
    output wire [3:0]  spi_io_oe,
    input  wire [3:0]  spi_io_in,

    // Control-plane requests from m3_qspi.
    input  wire        indirect_busy,
    input  wire        erase_req,
    input  wire [2:0]  erase_command,
    input  wire [23:0] erase_address,
    input  wire        id_req,
    input  wire        quad_enable_req,
    input  wire        wren_only_req,
    input  wire        reset_only_req,
    input  wire        error_clear,
    output wire        flash_busy,
    output wire        flash_error,
    output wire [7:0]  flash_status_sr1,
    output wire [31:0] flash_jedec_id,
    output wire        flash_quad_enabled,
    output wire [31:0] debug_program_data,
    output wire [23:0] debug_program_address,
    output wire [3:0]  debug_program_wstrb,
    output wire [31:0] debug_program_wire_data,

    // Reported to the SoC so cached flash lines can be invalidated.
    output reg         flash_changed,
    output wire        bus_owned,
    input  wire        cache_invalidate,
    input  wire        xip_dual_mode
);
    localparam [31:0] XIP_END = XIP_BASE + XIP_SIZE;

    localparam [1:0] PORT_IDLE = 2'd0;
    localparam [1:0] PORT_WAIT = 2'd1;
    localparam [1:0] PORT_RESP = 2'd2;

    localparam [1:0] PORT_I = 2'd0;
    localparam [1:0] PORT_D = 2'd1;
    localparam [1:0] PORT_CTRL = 2'd2;

    localparam [3:0] ACT_READ     = 4'd0;
    localparam [3:0] ACT_PROGRAM  = 4'd1;
    localparam [3:0] ACT_ERASE    = 4'd2;
    localparam [3:0] ACT_STATUS   = 4'd3;
    localparam [3:0] ACT_READ_ID  = 4'd4;
    localparam [3:0] ACT_QUAD_SR2 = 4'd5;
    localparam [3:0] ACT_QUAD_SR1 = 4'd6;
    localparam [3:0] ACT_QUAD_WRITE = 4'd7;
    localparam [3:0] ACT_RESET_ENABLE = 4'd8;
    localparam [3:0] ACT_RESET    = 4'd9;
    localparam [3:0] ACT_WRITE_DISABLE = 4'd10;

    localparam [1:0] SUB_WREN  = 2'd0;
    localparam [1:0] SUB_MAIN  = 2'd1;
    localparam [1:0] SUB_POLL  = 2'd2;
    localparam [1:0] SUB_WREN_STATUS = 2'd3;

    localparam [3:0] ST_IDLE        = 4'd0;
    localparam [3:0] ST_ASSERT_CS   = 4'd1;
    localparam [3:0] ST_WAIT_RISE   = 4'd2;
    localparam [3:0] ST_WAIT_FALL   = 4'd3;
    localparam [3:0] ST_BYTE_END    = 4'd4;
    localparam [3:0] ST_DEASSERT_CS = 4'd5;
    localparam [3:0] ST_FRAME_GAP   = 4'd6;
    localparam [3:0] ST_POLL_DELAY  = 4'd7;
    localparam [3:0] ST_RESET_DELAY = 4'd8;
    localparam [3:0] ST_PROGRAM_LOAD = 4'd9;
    localparam [3:0] ST_FRAME_SETUP = 4'd10;
    localparam [3:0] ST_DESELECT_DELAY = 4'd11;
    localparam [3:0] ST_LINE_WAIT = 4'd12;

    localparam [2:0] ERASE_SECTOR_4K = 3'd1;
    localparam [2:0] ERASE_BLOCK_32K = 3'd2;
    localparam [2:0] ERASE_BLOCK_64K = 3'd3;
    localparam [2:0] ERASE_CHIP      = 3'd4;

    // tPP is 3 ms maximum on the W25Q64FV. At the Tang's 13.5 MHz SoC clock,
    // 50000 cycles is 3.7 ms and lets the first BUSY read occur after the
    // device has definitely entered its self-timed program operation.
    localparam [15:0] PROGRAM_POLL_DELAY = 16'd50000;
    localparam [8:0]  PROGRAM_BLOCK_BYTES = 9'd256;

    reg [1:0]  i_state_q;
    reg [1:0]  d_state_q;
    reg [31:0] i_req_addr_q;
    reg [31:0] d_req_addr_q;
    reg [31:0] d_req_wdata_q;
    reg [3:0]  d_req_wstrb_q;
    reg        i_req_q;
    reg        d_req_q;
    reg        i_req_write_q;
    reg        d_req_write_q;
    reg        i_resp_error_q;
    reg        d_resp_error_q;
    reg [31:0] i_resp_data_q;
    reg [31:0] d_resp_data_q;

    reg [23:0] i_line_tag_q;
    reg [23:0] d_line_tag_q;
    reg [127:0] i_line_data_q;
    reg [127:0] d_line_data_q;
    reg        i_line_valid_q;
    reg        d_line_valid_q;

    reg        active_q;
    reg [1:0]  active_port_q;
    reg [3:0]  action_q;
    reg [1:0]  subop_q;
    reg [23:0] active_addr_q;
    reg        line_reader_start_q;
    reg [31:0] active_wdata_q;
    reg [3:0]  active_wstrb_q;
    reg [2:0]  erase_command_q;
    reg [63:0] program_valid_q;
    reg [23:0] program_base_q;

    reg [3:0]  state_q;
    reg [2:0]  bit_index_q;
    reg [8:0]  byte_index_q;
    reg [8:0]  frame_bytes_q;
    reg [8:0]  frame_read_from_q;
    reg        frame_has_read_q;
    reg [7:0]  tx_shift_q;
    reg [7:0]  rx_shift_q;
    reg [7:0]  rx_accum_q;
    reg [7:0]  status_sr1_q;
    reg [7:0]  status_sr2_q;
    reg [31:0] jedec_id_q;
    reg [127:0] line_build_q;
    reg [31:0] half_count_q;
    reg [15:0] poll_delay_q;
    reg        sclk_q;
    reg        cs_n_q;
    reg        io_oe_q;
    reg        error_q;
    reg [31:0] debug_program_data_q;
    reg [23:0] debug_program_address_q;
    reg [3:0]  debug_program_wstrb_q;
    reg [31:0] debug_program_wire_data_q;
    reg [7:0]  tx_byte_q;
    reg        i_ack_q;
    reg        d_ack_q;
    reg        i_done_q;
    reg        d_done_q;
    reg        quad_first_read_q;
    reg        wren_only_q;
    reg        reset_only_q;
    reg [31:0] program_word_q;
    wire       buffer_write_en;
    wire [5:0] buffer_write_address;
    wire       buffer_read_en;
    wire [5:0] buffer_read_address;
    wire [31:0] buffer_read_data;

    // Single-lane command/address phases use IO2 as /WP and IO3 as /HOLD,
    // so drive both high. Quad program data and quad reads own all lanes.
    wire [31:0] half_div_value =
        (CLOCK_DIV <= 0) ? 32'd1 : CLOCK_DIV;
    wire half_boundary =
        (half_count_q + 32'd1) >= half_div_value;
    wire current_read_byte =
        frame_has_read_q &&
        (byte_index_q >= frame_read_from_q);
    wire current_quad_byte = 1'b0;
    wire management_frame = 1'b1;
    wire [31:0] translated_i_addr = i_req_addr_q - XIP_BASE;
    wire [31:0] translated_d_addr = d_req_addr_q - XIP_BASE;
    wire [63:0] incoming_program_mask =
        64'd1 << d_req_addr_q[7:2];
    wire [23:0] line_reader_address =
        (i_req_q && !i_done_q) ?
            {translated_i_addr[23:4], 4'b0000} :
            {translated_d_addr[23:4], 4'b0000};
    wire        line_reader_sclk;
    wire        line_reader_cs_n;
    wire [3:0]  line_reader_io_out;
    wire [3:0]  line_reader_io_oe;
    wire        line_reader_done;
    wire [127:0] line_reader_data;

    m3_w25q64_line_reader #(
        .CLOCK_DIV(CLOCK_DIV)
    ) xip_line_reader (
        .clk(clk),
        .reset_n(reset_n),
        .start(line_reader_start_q),
        .dual_mode(xip_dual_mode),
        // active_addr_q is latched in ST_IDLE on the same clock that
        // schedules line_reader_start_q. Use the latched address here:
        // line_reader_address is combinational and could switch to a newly
        // arriving higher-priority instruction request during the start
        // cycle, causing a pending data read to receive an instruction line.
        .address(active_addr_q),
        .spi_sclk(line_reader_sclk),
        .spi_cs_n(line_reader_cs_n),
        .spi_io_out(line_reader_io_out),
        .spi_io_oe(line_reader_io_oe),
        .spi_io_in(spi_io_in),
        .busy(),
        .done(line_reader_done),
        .line_data(line_reader_data)
    );

    function [23:0] flash_address;
        input [31:0] address;
        reg [31:0] offset;
        begin
            offset = address - XIP_BASE;
            flash_address = offset[23:0];
        end
    endfunction

    wire [23:0] incoming_flash_address = flash_address(d_req_addr_q);

    function [7:0] selected_data_byte;
        input [31:0] data;
        input [1:0]  index;
        begin
            case (index)
                2'd0: selected_data_byte = data[7:0];
                2'd1: selected_data_byte = data[15:8];
                2'd2: selected_data_byte = data[23:16];
                default: selected_data_byte = data[31:24];
            endcase
        end
    endfunction

    function [7:0] erase_opcode;
        input [2:0] command;
        begin
            case (command)
                ERASE_SECTOR_4K: erase_opcode = 8'h20;
                ERASE_BLOCK_32K: erase_opcode = 8'h52;
                ERASE_BLOCK_64K: erase_opcode = 8'hD8;
                default:         erase_opcode = 8'hC7;
            endcase
        end
    endfunction

    function [7:0] frame_tx_byte;
        input [3:0] action;
        input [1:0] subop;
        input [8:0] index;
        input [23:0] address;
        input [31:0] data;
        input [2:0] erase_command_value;
        input [7:0] status_one;
        input [7:0] status_two;
        begin
            frame_tx_byte = 8'h00;
            case (action)
                ACT_READ: begin
                    case (index)
                        6'd0: frame_tx_byte = 8'h03;
                        6'd1: frame_tx_byte = address[23:16];
                        6'd2: frame_tx_byte = address[15:8];
                        6'd3: frame_tx_byte = address[7:0];
                        default: frame_tx_byte = 8'h00;
                    endcase
                end

                ACT_PROGRAM: begin
                    if (subop == SUB_WREN) begin
                        frame_tx_byte = 8'h06;
                    end else if (subop == SUB_WREN_STATUS) begin
                        frame_tx_byte = 8'h05;
                    end else if (subop == SUB_POLL) begin
                        frame_tx_byte = 8'h05;
                    end else begin
                        case (index)
                            8'd0: frame_tx_byte = 8'h02;
                            8'd1: frame_tx_byte = address[23:16];
                            8'd2: frame_tx_byte = address[15:8];
                            default: frame_tx_byte = address[7:0];
                        endcase
                    end
                end

                ACT_ERASE: begin
                    if (subop == SUB_WREN) begin
                        frame_tx_byte = 8'h06;
                    end else if (subop == SUB_POLL) begin
                        frame_tx_byte = 8'h05;
                    end else begin
                        case (index)
                            6'd0: frame_tx_byte =
                                erase_opcode(erase_command_value);
                            6'd1: frame_tx_byte = address[23:16];
                            6'd2: frame_tx_byte = address[15:8];
                            default: frame_tx_byte = address[7:0];
                        endcase
                    end
                end

                ACT_STATUS: frame_tx_byte = 8'h05;
                ACT_READ_ID: frame_tx_byte = 8'h9F;
                ACT_QUAD_SR2: frame_tx_byte = 8'h35;
                ACT_QUAD_SR1: frame_tx_byte = 8'h05;
                ACT_QUAD_WRITE: begin
                    if (subop == SUB_WREN)
                        frame_tx_byte = 8'h06;
                    else if (subop == SUB_POLL)
                        frame_tx_byte = 8'h05;
                    else begin
                        case (index)
                            6'd0: frame_tx_byte = 8'h01;
                            6'd1: frame_tx_byte = status_one;
                            default: frame_tx_byte = status_two | 8'h02;
                        endcase
                    end
                end
                ACT_RESET_ENABLE: frame_tx_byte = 8'h66;
                ACT_RESET:        frame_tx_byte = 8'h99;
                ACT_WRITE_DISABLE: frame_tx_byte = 8'h04;
                default: frame_tx_byte = 8'h00;
            endcase
        end
    endfunction

    function [8:0] frame_length;
        input [3:0] action;
        input [1:0] subop;
        input [2:0] erase_command_value;
        begin
            case (action)
                ACT_READ: frame_length = 6'd20;
                ACT_READ_ID: frame_length = 6'd4;
                ACT_STATUS: frame_length = 6'd2;
                ACT_QUAD_SR2: frame_length = 6'd2;
                ACT_QUAD_SR1: frame_length = 6'd2;
                ACT_QUAD_WRITE:
                    frame_length =
                        (subop == SUB_WREN) ? 6'd1 :
                        (subop == SUB_POLL) ? 6'd2 : 6'd3;
                ACT_PROGRAM:
                    frame_length =
                        (subop == SUB_WREN) ? 9'd1 :
                        (subop == SUB_WREN_STATUS) ? 9'd2 :
                        (subop == SUB_POLL) ? 9'd2 :
                        (9'd4 + PROGRAM_BLOCK_BYTES);
                ACT_ERASE:
                    if (subop == SUB_WREN)
                        frame_length = 6'd1;
                    else if (subop == SUB_POLL)
                        frame_length = 6'd2;
                    else if (erase_command_value == ERASE_CHIP)
                        frame_length = 6'd1;
                    else
                        frame_length = 6'd4;
                ACT_RESET_ENABLE, ACT_RESET, ACT_WRITE_DISABLE:
                    frame_length = 8'd1;
                default: frame_length = 6'd1;
            endcase
        end
    endfunction

    function [8:0] frame_read_from;
        input [3:0] action;
        input [1:0] subop;
        begin
            case (action)
                ACT_READ: frame_read_from = 6'd4;
                ACT_READ_ID: frame_read_from = 6'd1;
                ACT_STATUS: frame_read_from = 6'd1;
                ACT_QUAD_SR2: frame_read_from = 6'd1;
                ACT_QUAD_SR1: frame_read_from = 6'd1;
                ACT_QUAD_WRITE: frame_read_from =
                    (subop == SUB_POLL) ? 6'd1 : 6'd63;
                ACT_PROGRAM: frame_read_from =
                    ((subop == SUB_POLL) ||
                     (subop == SUB_WREN_STATUS)) ? 8'd1 : 8'd255;
                ACT_ERASE: frame_read_from =
                    (subop == SUB_POLL) ? 6'd1 : 6'd63;
                ACT_RESET_ENABLE, ACT_RESET, ACT_WRITE_DISABLE:
                    frame_read_from = 8'd255;
                default: frame_read_from = 6'd63;
            endcase
        end
    endfunction

    wire [8:0] next_byte_index = byte_index_q + 9'd1;
    wire next_byte_is_quad_turnaround =
        (action_q == ACT_READ) && (next_byte_index == 9'd4);
    wire next_byte_io_enable =
        !frame_has_read_q ||
        ((next_byte_index < frame_read_from_q) &&
         !next_byte_is_quad_turnaround);
    wire next_byte_is_program_data =
        (action_q == ACT_PROGRAM) && (subop_q == SUB_MAIN) &&
        (next_byte_index >= 9'd4) &&
        (next_byte_index < (9'd4 + PROGRAM_BLOCK_BYTES));
    wire next_byte_starts_program_word =
        next_byte_is_program_data && (next_byte_index[1:0] == 2'b00);
    assign buffer_read_en =
        (state_q == ST_BYTE_END) && next_byte_starts_program_word;
    assign buffer_read_address =
        next_byte_index[7:2] - 6'd1;
    wire [7:0] next_frame_byte =
        next_byte_is_program_data ?
            selected_data_byte(program_word_q, next_byte_index[1:0]) :
        frame_tx_byte(action_q, subop_q, next_byte_index,
                      active_addr_q, active_wdata_q, erase_command_q,
                      status_sr1_q, status_sr2_q);

    assign buffer_write_en =
        (state_q == ST_IDLE) && d_req_q && !d_done_q &&
        d_req_write_q;
    assign buffer_write_address = d_req_addr_q[7:2];

    m3_w25q64_page_buffer page_buffer (
        .clk(clk),
        .write_en(buffer_write_en),
        .write_address(buffer_write_address),
        .write_data(d_req_wdata_q),
        .read_en(buffer_read_en),
        .read_address(buffer_read_address),
        .read_data(buffer_read_data)
    );

    assign spi_sclk =
        (state_q == ST_LINE_WAIT) ? line_reader_sclk : sclk_q;
    assign spi_cs_n =
        (state_q == ST_LINE_WAIT) ? line_reader_cs_n : cs_n_q;
    assign spi_io_out = (state_q == ST_LINE_WAIT) ?
        line_reader_io_out :
        (management_frame ?
            {2'b11, 1'b0, tx_shift_q[7]} :
            {3'b000, tx_shift_q[7]});
    assign spi_io_oe = (state_q == ST_LINE_WAIT) ?
        line_reader_io_oe :
        (management_frame ?
            {2'b11, 1'b0, io_oe_q} :
            {3'b000, io_oe_q});

    assign i_s_ahb_hreadyout =
        (i_state_q == PORT_IDLE) || (i_state_q == PORT_RESP);
    assign d_s_ahb_hreadyout =
        (d_state_q == PORT_IDLE) || (d_state_q == PORT_RESP);
    assign i_s_ahb_hresp =
        (i_state_q == PORT_RESP) ? i_resp_error_q : 1'b0;
    assign d_s_ahb_hresp =
        (d_state_q == PORT_RESP) ? d_resp_error_q : 1'b0;
    assign i_s_ahb_hrdata =
        (i_state_q == PORT_RESP) ? i_resp_data_q : 32'b0;
    assign d_s_ahb_hrdata =
        (d_state_q == PORT_RESP) ? d_resp_data_q : 32'b0;

    assign flash_busy = active_q;
    assign flash_error = error_q;
    assign flash_status_sr1 = status_sr1_q;
    assign flash_jedec_id = jedec_id_q;
    assign flash_quad_enabled = status_sr2_q[1];
    assign debug_program_data = debug_program_data_q;
    assign debug_program_address = debug_program_address_q;
    assign debug_program_wstrb = debug_program_wstrb_q;
    assign debug_program_wire_data = debug_program_wire_data_q;
    // m3_qspi refuses to launch while this engine owns the pins. The inverse
    // interlock is equally important: a CPU cache miss during an indirect
    // QSPI command may only become pending; it must not take the pins until
    // that command completes.
    assign bus_owned =
        (active_q || i_req_q || d_req_q) && !indirect_busy;

    wire i_address_ok =
        (i_req_addr_q >= XIP_BASE) && (i_req_addr_q < XIP_END);
    wire d_address_ok =
        (d_req_addr_q >= XIP_BASE) && (d_req_addr_q < XIP_END);
    wire [23:0] i_request_line = translated_i_addr[23:4];
    wire [23:0] d_request_line = translated_d_addr[23:4];
    wire i_line_hit =
        !i_req_write_q && i_address_ok && i_line_valid_q &&
        (i_line_tag_q == i_request_line);
    wire d_line_hit =
        !d_req_write_q && d_address_ok && d_line_valid_q &&
        (d_line_tag_q == d_request_line);

    reg [31:0] i_line_word;
    reg [31:0] d_line_word;

    always @* begin
        case (i_req_addr_q[3:2])
            2'd0: i_line_word = i_line_data_q[31:0];
            2'd1: i_line_word = i_line_data_q[63:32];
            2'd2: i_line_word = i_line_data_q[95:64];
            default: i_line_word = i_line_data_q[127:96];
        endcase
    end

    always @* begin
        case (d_req_addr_q[3:2])
            2'd0: d_line_word = d_line_data_q[31:0];
            2'd1: d_line_word = d_line_data_q[63:32];
            2'd2: d_line_word = d_line_data_q[95:64];
            default: d_line_word = d_line_data_q[127:96];
        endcase
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            i_state_q        <= PORT_IDLE;
            i_req_addr_q     <= 32'b0;
            i_req_write_q    <= 1'b0;
            i_req_q          <= 1'b0;
            i_resp_error_q   <= 1'b0;
            i_resp_data_q    <= 32'b0;
        end else begin
            case (i_state_q)
                PORT_IDLE: begin
                    if (i_s_ahb_hready && i_s_ahb_htrans[1]) begin
                        i_req_addr_q  <= i_s_ahb_haddr;
                        i_req_write_q <= i_s_ahb_hwrite;
                        if (i_s_ahb_hwrite ||
                            (i_s_ahb_hsize > 3'b010) ||
                            i_s_ahb_haddr[1:0] != 2'b00 ||
                            i_s_ahb_haddr < XIP_BASE ||
                            i_s_ahb_haddr >= XIP_END) begin
                            i_resp_error_q <= 1'b1;
                            i_resp_data_q  <= 32'b0;
                            i_state_q      <= PORT_RESP;
                        end else begin
                            i_req_q   <= 1'b1;
                            i_state_q <= PORT_WAIT;
                        end
                    end
                end

                PORT_WAIT: begin
                    if (i_ack_q) begin
`ifdef W25Q64_DEBUG
                        $display("W25Q64 I AHB complete addr=%08h index=%0d bits=%b line=%032h words=%08h %08h %08h %08h selected=%08h",
                                 i_req_addr_q, i_req_addr_q[3:2],
                                 i_req_addr_q[3:2], i_line_data_q,
                                 i_line_data_q[127:96],
                                 i_line_data_q[95:64],
                                 i_line_data_q[63:32],
                                 i_line_data_q[31:0],
                                 i_line_word);
`endif
                        i_req_q        <= 1'b0;
                        i_resp_error_q <= 1'b0;
                        i_resp_data_q  <= i_line_word;
                        i_state_q      <= PORT_RESP;
                    end
                end

                PORT_RESP: i_state_q <= PORT_IDLE;
                default:   i_state_q <= PORT_IDLE;
            endcase
        end
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            d_state_q        <= PORT_IDLE;
            d_req_addr_q     <= 32'b0;
            d_req_wdata_q    <= 32'b0;
            d_req_wstrb_q    <= 4'b0;
            d_req_write_q    <= 1'b0;
            d_req_q          <= 1'b0;
            d_resp_error_q   <= 1'b0;
            d_resp_data_q    <= 32'b0;
        end else begin
            case (d_state_q)
                PORT_IDLE: begin
                    if (d_s_ahb_hready && d_s_ahb_htrans[1]) begin
                        d_req_addr_q  <= d_s_ahb_haddr;
                        d_req_wdata_q <= d_s_ahb_hwdata;
                        d_req_wstrb_q <= d_s_ahb_hstrb;
                        d_req_write_q <= d_s_ahb_hwrite;
                        if (d_s_ahb_hsize > 3'b010 ||
                            d_s_ahb_haddr[1:0] != 2'b00 ||
                            d_s_ahb_haddr < XIP_BASE ||
                            d_s_ahb_haddr >= XIP_END) begin
                            d_resp_error_q <= 1'b1;
                            d_resp_data_q  <= 32'b0;
                            d_state_q      <= PORT_RESP;
                        end else begin
                            d_req_q   <= 1'b1;
                            d_state_q <= PORT_WAIT;
                        end
                    end
                end

                PORT_WAIT: begin
                    if (d_ack_q) begin
`ifdef W25Q64_DEBUG
                        $display("W25Q64 D AHB complete addr=%08h index=%0d valid=%b tag=%06h line=%032h selected=%08h",
                                 d_req_addr_q, d_req_addr_q[3:2],
                                 d_line_valid_q, d_line_tag_q,
                                 d_line_data_q, d_line_word);
`endif
                        d_req_q        <= 1'b0;
                        d_resp_error_q <= error_q;
                        d_resp_data_q  <= d_line_word;
                        d_state_q      <= PORT_RESP;
                    end
                end

                PORT_RESP: d_state_q <= PORT_IDLE;
                default:   d_state_q <= PORT_IDLE;
            endcase
        end
    end

    // The management transaction engine serializes ID, status, program, and
    // erase commands. XIP reads are handled independently by xip_line_reader
    // above and return complete 16-byte lines through ST_LINE_WAIT.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            active_q          <= 1'b0;
            active_port_q     <= PORT_CTRL;
            action_q          <= ACT_STATUS;
            subop_q           <= SUB_MAIN;
            active_addr_q     <= 24'b0;
            line_reader_start_q <= 1'b0;
            active_wdata_q    <= 32'b0;
            active_wstrb_q    <= 4'b0;
            erase_command_q   <= 3'b0;
            state_q           <= ST_IDLE;
            bit_index_q       <= 3'd0;
            byte_index_q      <= 6'd0;
            frame_bytes_q     <= 6'd0;
            frame_read_from_q <= 6'd63;
            frame_has_read_q  <= 1'b0;
            tx_shift_q        <= 8'b0;
            rx_shift_q        <= 8'b0;
            rx_accum_q        <= 8'b0;
            status_sr1_q      <= 8'b0;
            jedec_id_q        <= 32'b0;
            line_build_q      <= 128'b0;
            half_count_q      <= 32'b0;
            poll_delay_q      <= 16'b0;
            sclk_q            <= 1'b0;
            cs_n_q            <= 1'b1;
            io_oe_q           <= 1'b0;
            error_q           <= 1'b0;
            flash_changed     <= 1'b0;
            i_done_q          <= 1'b0;
            d_done_q          <= 1'b0;
            quad_first_read_q <= 1'b0;
            wren_only_q       <= 1'b0;
            reset_only_q      <= 1'b0;
            program_valid_q   <= 64'b0;
            program_base_q    <= 24'b0;
            program_word_q    <= 32'b0;
            debug_program_data_q <= 32'b0;
            debug_program_address_q <= 24'b0;
            debug_program_wstrb_q <= 4'b0;
            debug_program_wire_data_q <= 32'b0;
            tx_byte_q <= 8'b0;
            i_line_tag_q      <= 24'b0;
            i_line_data_q     <= 128'b0;
            i_line_valid_q    <= 1'b0;
            d_line_tag_q      <= 24'b0;
            d_line_data_q     <= 128'b0;
            d_line_valid_q    <= 1'b0;
        end else begin
            flash_changed <= 1'b0;
            i_ack_q <= 1'b0;
            d_ack_q <= 1'b0;
            line_reader_start_q <= 1'b0;

            if (!i_req_q)
                i_done_q <= 1'b0;
            if (!d_req_q)
                d_done_q <= 1'b0;

            if (error_clear)
                error_q <= 1'b0;

            if (erase_req && active_q)
                error_q <= 1'b1;

            case (state_q)
                ST_IDLE: begin
                    cs_n_q      <= 1'b1;
                    sclk_q      <= 1'b0;
                    io_oe_q     <= 1'b0;
                    half_count_q <= 32'd0;

                    // Cache hits are read accelerations only. A data-port
                    // write to a cached line is a flash-program operation and
                    // must never be acknowledged as a line hit.
                    if ((i_req_q && !i_done_q && i_line_hit) ||
                        (d_req_q && !d_done_q && !d_req_write_q &&
                         d_line_hit)) begin
                        if (i_req_q && !i_done_q && i_line_hit) begin
                            i_ack_q <= 1'b1;
                            i_done_q <= 1'b1;
                        end else begin
                            d_ack_q <= 1'b1;
                            d_done_q <= 1'b1;
                        end
                    end else if (!indirect_busy) begin
                    if (((i_req_q && !i_done_q) ||
                         (d_req_q && !d_done_q && !d_req_write_q))) begin
                        active_q        <= 1'b1;
                        active_port_q   <= (i_req_q && !i_done_q) ?
                                           PORT_I : PORT_D;
                        active_addr_q   <= line_reader_address;
                        line_reader_start_q <= 1'b1;
                        state_q         <= ST_LINE_WAIT;
                    end else if (erase_req) begin
                        program_valid_q <= 64'b0;
                        active_q        <= 1'b1;
                        active_port_q   <= PORT_CTRL;
                        action_q        <= ACT_ERASE;
                        subop_q         <= SUB_WREN;
                        active_addr_q   <= erase_address;
                        erase_command_q <= erase_command;
                        byte_index_q    <= 6'd0;
                        frame_bytes_q   <= 6'd1;
                        frame_read_from_q <= 6'd63;
                        frame_has_read_q  <= 1'b0;
                        tx_shift_q      <= 8'h06;
                        state_q         <= ST_ASSERT_CS;
                    end else if (id_req) begin
                        active_q        <= 1'b1;
                        active_port_q   <= PORT_CTRL;
                        action_q        <= ACT_READ_ID;
                        subop_q         <= SUB_MAIN;
                        byte_index_q    <= 6'd0;
                        frame_bytes_q   <= 6'd4;
                        frame_read_from_q <= 6'd1;
                        frame_has_read_q  <= 1'b1;
                        jedec_id_q      <= 32'b0;
                        tx_shift_q      <= 8'h9F;
                        state_q         <= ST_ASSERT_CS;
                    end else if (wren_only_req) begin
                        active_q        <= 1'b1;
                        active_port_q   <= PORT_CTRL;
                        action_q        <= ACT_PROGRAM;
                        subop_q         <= SUB_WREN;
                        wren_only_q     <= 1'b1;
                        byte_index_q    <= 6'd0;
                        frame_bytes_q   <= 6'd1;
                        frame_read_from_q <= 6'd63;
                        frame_has_read_q  <= 1'b0;
                        tx_shift_q      <= 8'h06;
                        state_q         <= ST_ASSERT_CS;
                    end else if (reset_only_req) begin
                        active_q          <= 1'b1;
                        active_port_q     <= PORT_CTRL;
                        action_q          <= ACT_RESET_ENABLE;
                        subop_q           <= SUB_MAIN;
                        reset_only_q      <= 1'b1;
                        program_valid_q   <= 64'b0;
                        byte_index_q      <= 8'd0;
                        frame_bytes_q     <= 8'd1;
                        frame_read_from_q <= 8'd255;
                        frame_has_read_q  <= 1'b0;
                        tx_shift_q        <= 8'h66;
                        state_q           <= ST_ASSERT_CS;
                    end else if (quad_enable_req) begin
                        active_q        <= 1'b1;
                        active_port_q   <= PORT_CTRL;
                        action_q        <= ACT_QUAD_SR2;
                        subop_q         <= SUB_MAIN;
                        byte_index_q    <= 6'd0;
                        frame_bytes_q   <= 6'd2;
                        frame_read_from_q <= 6'd1;
                        frame_has_read_q  <= 1'b1;
                        tx_shift_q      <= 8'h35;
                        quad_first_read_q <= 1'b1;
                        state_q         <= ST_ASSERT_CS;
                    end else if (i_req_q && !i_done_q) begin
                        active_q        <= 1'b1;
                        active_port_q   <= PORT_I;
                        action_q        <= ACT_READ;
                        subop_q         <= SUB_MAIN;
                        active_addr_q <= flash_address(
                            XIP_BASE + {translated_i_addr[23:4], 4'b0000}
                        );
                        byte_index_q    <= 6'd0;
                        frame_bytes_q   <= 6'd20;
                        frame_read_from_q <= 6'd4;
                        frame_has_read_q  <= 1'b1;
                        line_build_q    <= 128'b0;
                        tx_shift_q      <= 8'h03;
                        state_q         <= ST_ASSERT_CS;
                    end else if (d_req_q && !d_done_q &&
                                 d_req_write_q) begin
                        program_valid_q <= program_valid_q |
                                           incoming_program_mask;
                        if (program_valid_q == 64'b0)
                            program_base_q <= {
                                incoming_flash_address[23:8], 8'b0
                            };

                        debug_program_wire_data_q <= 32'b0;
                        debug_program_data_q <= d_req_wdata_q;
                        debug_program_address_q <=
                            incoming_flash_address;
                        debug_program_wstrb_q <= d_req_wstrb_q;

                        if ((program_valid_q | incoming_program_mask) ==
                            64'hFFFF_FFFF_FFFF_FFFF) begin
                            active_q        <= 1'b1;
                            active_port_q   <= PORT_D;
                            action_q        <= ACT_PROGRAM;
                            subop_q         <= SUB_WREN;
                            active_addr_q   <= program_base_q;
                            byte_index_q    <= 8'd0;
                            frame_bytes_q   <= 8'd1;
                            frame_read_from_q <= 8'd255;
                            frame_has_read_q  <= 1'b0;
                            tx_shift_q      <= 8'h06;
                            state_q         <= ST_ASSERT_CS;
                        end else begin
                            d_ack_q  <= 1'b1;
                            d_done_q <= 1'b1;
                        end
                    end else if (d_req_q && !d_done_q) begin
                        active_q        <= 1'b1;
                        active_port_q   <= PORT_D;
                        active_wdata_q  <= d_req_wdata_q;
                        active_wstrb_q  <= d_req_wstrb_q;
                        action_q      <= ACT_READ;
                        subop_q       <= SUB_MAIN;
                        active_addr_q <= flash_address(
                            XIP_BASE + {translated_d_addr[23:4], 4'b0000}
                        );
                        frame_bytes_q <= 8'd20;
                        frame_read_from_q <= 8'd4;
                        frame_has_read_q  <= 1'b1;
                        line_build_q  <= 128'b0;
                        tx_shift_q    <= 8'h03;
                        byte_index_q <= 6'd0;
                        state_q      <= ST_ASSERT_CS;
                    end
                    end
                end

                ST_LINE_WAIT: begin
                    cs_n_q       <= 1'b1;
                    sclk_q       <= 1'b0;
                    io_oe_q      <= 1'b0;
                    half_count_q <= 32'd0;

                    if (line_reader_done) begin
                        active_q <= 1'b0;
                        state_q  <= ST_IDLE;
                        if (active_port_q == PORT_I) begin
                            i_line_tag_q   <= active_addr_q[23:4];
                            i_line_data_q  <= line_reader_data;
                            i_line_valid_q <= 1'b1;
                            i_ack_q        <= 1'b1;
                            i_done_q       <= 1'b1;
                        end else begin
                            d_line_tag_q   <= active_addr_q[23:4];
                            d_line_data_q  <= line_reader_data;
                            d_line_valid_q <= 1'b1;
                            d_ack_q        <= 1'b1;
                            d_done_q       <= 1'b1;
                        end
                    end
                end

                ST_ASSERT_CS: begin
                    cs_n_q       <= 1'b0;
                    sclk_q       <= 1'b0;
                    bit_index_q  <= 3'd0;
                    rx_accum_q   <= 8'd0;
                    tx_byte_q    <= tx_shift_q;
                    io_oe_q      <= !frame_has_read_q ||
                                    (byte_index_q < frame_read_from_q);
                    half_count_q <= 32'd0;
                    state_q      <= ST_FRAME_SETUP;
                end

                ST_FRAME_SETUP: begin
                    cs_n_q <= 1'b0;
                    sclk_q <= 1'b0;
                    if (half_count_q >= 32'd15) begin
                        half_count_q <= 32'd0;
                        state_q <= ST_WAIT_RISE;
                    end else begin
                        half_count_q <= half_count_q + 32'd1;
                    end
                end

                ST_WAIT_RISE: begin
                    if (half_boundary) begin
                        half_count_q <= 32'd0;
                        sclk_q       <= 1'b1;
                        if (current_quad_byte)
                            rx_accum_q <= {
                                rx_accum_q[3:0],
                                spi_io_in[3], spi_io_in[2],
                                spi_io_in[1], spi_io_in[0]
                            };
                        else if (current_read_byte)
                            rx_accum_q <= {rx_accum_q[6:0],
                                           spi_io_in[1]};
                        state_q <= ST_WAIT_FALL;
                    end else begin
                        half_count_q <= half_count_q + 32'd1;
                    end
                end

                ST_WAIT_FALL: begin
                    if (half_boundary) begin
                        half_count_q <= 32'd0;
                        sclk_q       <= 1'b0;
                        tx_shift_q <= {tx_shift_q[6:0], 1'b0};
                        if ((current_quad_byte &&
                             (bit_index_q == 3'd1)) ||
                            (!current_quad_byte &&
                             (bit_index_q == 3'd7))) begin
                            bit_index_q <= 3'd0;
                            state_q     <= ST_BYTE_END;
                        end else begin
                            bit_index_q <= bit_index_q + 3'd1;
                            state_q     <= ST_WAIT_RISE;
                        end
                    end else begin
                        half_count_q <= half_count_q + 32'd1;
                    end
                end

                ST_BYTE_END: begin
                    if ((action_q == ACT_PROGRAM) &&
                        (subop_q == SUB_MAIN) &&
                        (byte_index_q >= 6'd4))
                        debug_program_wire_data_q <= {
                            debug_program_wire_data_q[23:0], tx_byte_q
                        };
                    if (current_read_byte) begin
`ifdef W25Q64_DEBUG
                        $display(
                            "W25Q64 RX action=%0d byte=%0d data=%02h oe=%b io=%b",
                            action_q, byte_index_q, rx_accum_q,
                            spi_io_oe, spi_io_in
                        );
`endif
                        if (action_q == ACT_READ)
                            line_build_q <= {rx_accum_q,
                                             line_build_q[127:8]};
                        else if (action_q == ACT_QUAD_SR2)
                            status_sr2_q <= rx_accum_q;
                        else
                            status_sr1_q <= rx_accum_q;

                        if (action_q == ACT_READ_ID)
                            jedec_id_q <= {jedec_id_q[23:0],
                                           rx_accum_q};
                    end

                    if ((byte_index_q + 9'd1) == frame_bytes_q) begin
                        half_count_q <= 32'd0;
                        state_q <= ST_DESELECT_DELAY;
                    end else begin
                        byte_index_q <= byte_index_q + 9'd1;
                        io_oe_q <= next_byte_io_enable;
                        if (next_byte_starts_program_word) begin
                            state_q <= ST_PROGRAM_LOAD;
                        end else begin
                            tx_shift_q <= next_frame_byte;
                            tx_byte_q  <= next_frame_byte;
                            state_q    <= ST_WAIT_RISE;
                        end
                    end
                end

                ST_PROGRAM_LOAD: begin
                    // The synchronous buffer read was issued on the previous
                    // byte boundary. Keep CS# low and insert one clock-low
                    // interval while installing the next data word.
                    program_word_q <= buffer_read_data;
                    tx_shift_q <= selected_data_byte(
                        buffer_read_data, byte_index_q[1:0]
                    );
                    tx_byte_q <= selected_data_byte(
                        buffer_read_data, byte_index_q[1:0]
                    );
                    state_q <= ST_WAIT_RISE;
                end

                ST_DESELECT_DELAY: begin
                    cs_n_q <= 1'b0;
                    sclk_q <= 1'b0;
                    io_oe_q <= 1'b0;
                    if (half_count_q >= 32'd15) begin
                        half_count_q <= 32'd0;
                        state_q <= ST_DEASSERT_CS;
                    end else begin
                        half_count_q <= half_count_q + 32'd1;
                    end
                end

                ST_DEASSERT_CS: begin
                    cs_n_q       <= 1'b1;
                    sclk_q       <= 1'b0;
                    io_oe_q      <= 1'b0;
                    half_count_q <= 32'd0;
                    state_q      <= ST_FRAME_GAP;
                end

                ST_FRAME_GAP: begin
                    // Keep CS# high long enough for command latching and for
                    // the W25Q write-enable state machine to settle between
                    // the WEL read and the following page-program frame.
                    if (half_count_q >= 32'd127) begin
`ifdef W25Q64_DEBUG
                        if (action_q == ACT_READ)
                            $display("W25Q64 FRAME read port=%0d addr=%06h line=%032h",
                                     active_port_q, active_addr_q,
                                     line_build_q);
`endif
                        half_count_q <= 32'd0;
                        state_q      <= ST_IDLE;

                        case (action_q)
                            ACT_READ: begin
                                active_q <= 1'b0;
                                if (active_port_q == PORT_I) begin
                                    i_line_tag_q   <= active_addr_q[23:4];
                                    i_line_data_q  <= line_build_q;
                                    i_line_valid_q <= 1'b1;
                                    i_ack_q        <= 1'b1;
                                    i_done_q       <= 1'b1;
                                end else begin
                                    d_line_tag_q   <= active_addr_q[23:4];
                                    d_line_data_q  <= line_build_q;
                                    d_line_valid_q <= 1'b1;
                                    d_ack_q        <= 1'b1;
                                    d_done_q       <= 1'b1;
                                end
                            end

                            ACT_PROGRAM: begin
                                if (subop_q == SUB_WREN) begin
                                    if (wren_only_q) begin
                                        wren_only_q <= 1'b0;
                                        active_q    <= 1'b0;
                                    end else begin
                                        subop_q       <= SUB_WREN_STATUS;
                                        byte_index_q  <= 8'd0;
                                        frame_bytes_q <= 8'd2;
                                        frame_read_from_q <= 8'd1;
                                        frame_has_read_q  <= 1'b1;
                                        tx_shift_q    <= 8'h05;
                                        state_q       <= ST_ASSERT_CS;
                                    end
                                end else if (subop_q == SUB_WREN_STATUS) begin
                                    if (status_sr1_q[1]) begin
                                        subop_q       <= SUB_MAIN;
                                        byte_index_q  <= 8'd0;
                                        frame_bytes_q <=
                                            8'd4 + PROGRAM_BLOCK_BYTES;
                                        frame_read_from_q <= 8'd255;
                                        frame_has_read_q  <= 1'b0;
                                        tx_shift_q    <= 8'h02;
                                        state_q       <= ST_ASSERT_CS;
                                    end else begin
                                        error_q  <= 1'b1;
                                        active_q <= 1'b0;
                                        program_valid_q <= 64'b0;
                                        d_ack_q  <= 1'b1;
                                        d_done_q <= 1'b1;
                                    end
                                end else if (subop_q == SUB_MAIN) begin
                                    subop_q      <= SUB_POLL;
                                    poll_delay_q <= PROGRAM_POLL_DELAY;
                                    state_q      <= ST_POLL_DELAY;
                                end else begin
                                    if (!status_sr1_q[0]) begin
                                        active_q <= 1'b0;
                                        d_ack_q  <= 1'b1;
                                        d_done_q <= 1'b1;
                                        program_valid_q <= 64'b0;
                                        d_line_valid_q <= 1'b0;
                                        i_line_valid_q <= 1'b0;
                                        flash_changed <= 1'b1;
                                    end else begin
                                        poll_delay_q <= PROGRAM_POLL_DELAY;
                                        state_q      <= ST_POLL_DELAY;
                                    end
                                end
                            end

                            ACT_ERASE: begin
                                if (subop_q == SUB_WREN) begin
                                    subop_q       <= SUB_MAIN;
                                    byte_index_q  <= 6'd0;
                                    frame_bytes_q <=
                                        (erase_command_q == ERASE_CHIP) ?
                                        6'd1 : 6'd4;
                                    frame_read_from_q <= 6'd63;
                                    frame_has_read_q  <= 1'b0;
                                    tx_shift_q    <= erase_opcode(erase_command_q);
                                    state_q       <= ST_ASSERT_CS;
                                end else if (subop_q == SUB_MAIN) begin
                                    subop_q      <= SUB_POLL;
                                    poll_delay_q <= 16'd128;
                                    state_q      <= ST_POLL_DELAY;
                                end else begin
                                    if (!status_sr1_q[0]) begin
                                        active_q <= 1'b0;
                                        i_line_valid_q <= 1'b0;
                                        d_line_valid_q <= 1'b0;
                                        flash_changed <= 1'b1;
                                    end else begin
                                        poll_delay_q <= 16'd128;
                                        state_q      <= ST_POLL_DELAY;
                                    end
                                end
                            end

                            ACT_STATUS: begin
                                active_q <= 1'b0;
                            end

                            ACT_READ_ID: begin
                                active_q <= 1'b0;
                            end

                            ACT_QUAD_SR2: begin
                                if (quad_first_read_q) begin
                                    quad_first_read_q <= 1'b0;
                                    action_q          <= ACT_QUAD_SR1;
                                    subop_q           <= SUB_MAIN;
                                    byte_index_q      <= 6'd0;
                                    frame_bytes_q     <= 6'd2;
                                    frame_read_from_q <= 6'd1;
                                    frame_has_read_q  <= 1'b1;
                                    tx_shift_q        <= 8'h05;
                                    state_q           <= ST_ASSERT_CS;
                                end else begin
                                    active_q <= 1'b0;
                                end
                            end

                            ACT_QUAD_SR1: begin
                                action_q          <= ACT_QUAD_WRITE;
                                subop_q           <= SUB_WREN;
                                byte_index_q      <= 6'd0;
                                frame_bytes_q     <= 6'd1;
                                frame_read_from_q <= 6'd63;
                                frame_has_read_q  <= 1'b0;
                                tx_shift_q        <= 8'h06;
                                state_q           <= ST_ASSERT_CS;
                            end

                            ACT_QUAD_WRITE: begin
                                if (subop_q == SUB_WREN) begin
                                    subop_q           <= SUB_MAIN;
                                    byte_index_q      <= 6'd0;
                                    frame_bytes_q     <= 6'd3;
                                    frame_read_from_q <= 6'd63;
                                    frame_has_read_q  <= 1'b0;
                                    tx_shift_q        <= 8'h01;
                                    state_q           <= ST_ASSERT_CS;
                                end else if (subop_q == SUB_MAIN) begin
                                    subop_q      <= SUB_POLL;
                                    poll_delay_q <= 16'd64;
                                    state_q      <= ST_POLL_DELAY;
                                end else begin
                                    if (!status_sr1_q[0]) begin
                                        action_q          <= ACT_QUAD_SR2;
                                        subop_q           <= SUB_MAIN;
                                        byte_index_q      <= 6'd0;
                                        frame_bytes_q     <= 6'd2;
                                        frame_read_from_q <= 6'd1;
                                        frame_has_read_q  <= 1'b1;
                                        tx_shift_q        <= 8'h35;
                                        state_q           <= ST_ASSERT_CS;
                                    end else begin
                                        poll_delay_q <= 16'd64;
                                        state_q      <= ST_POLL_DELAY;
                                    end
                                end
                            end

                            ACT_RESET_ENABLE: begin
                                action_q      <= ACT_RESET;
                                byte_index_q  <= 8'd0;
                                frame_bytes_q <= 8'd1;
                                frame_read_from_q <= 8'd255;
                                frame_has_read_q  <= 1'b0;
                                tx_shift_q    <= 8'h99;
                                state_q       <= ST_ASSERT_CS;
                            end

                            ACT_RESET: begin
                                poll_delay_q <= 16'd512;
                                subop_q      <= SUB_WREN;
                                state_q      <= ST_RESET_DELAY;
                            end

                            ACT_WRITE_DISABLE: begin
                                action_q      <= ACT_PROGRAM;
                                subop_q       <= SUB_WREN;
                                byte_index_q  <= 8'd0;
                                frame_bytes_q <= 8'd1;
                                frame_read_from_q <= 8'd255;
                                frame_has_read_q  <= 1'b0;
                                tx_shift_q    <= 8'h06;
                                state_q       <= ST_ASSERT_CS;
                            end

                            default: active_q <= 1'b0;
                        endcase
                    end else begin
                        half_count_q <= half_count_q + 32'd1;
                    end
                end

                ST_POLL_DELAY: begin
                    cs_n_q <= 1'b1;
                    sclk_q <= 1'b0;
                    if (poll_delay_q == 16'd0) begin
                        byte_index_q      <= 6'd0;
                        frame_bytes_q     <= 6'd2;
                        frame_read_from_q <= 6'd1;
                        frame_has_read_q  <= 1'b1;
                        tx_shift_q        <= 8'h05;
                        state_q           <= ST_ASSERT_CS;
                    end else begin
                        poll_delay_q <= poll_delay_q - 16'd1;
                    end
                end

                ST_RESET_DELAY: begin
                    cs_n_q <= 1'b1;
                    sclk_q <= 1'b0;
                    if (poll_delay_q == 16'd0) begin
                        if (reset_only_q) begin
                            reset_only_q <= 1'b0;
                            active_q     <= 1'b0;
                            state_q      <= ST_IDLE;
                        end else begin
                            action_q        <= ACT_PROGRAM;
                            subop_q         <= SUB_WREN;
                            active_port_q   <= PORT_D;
                            byte_index_q    <= 8'd0;
                            frame_bytes_q   <= 8'd1;
                            frame_read_from_q <= 8'd255;
                            frame_has_read_q  <= 1'b0;
                            tx_shift_q      <= 8'h06;
                            state_q         <= ST_ASSERT_CS;
                        end
                    end else begin
                        poll_delay_q <= poll_delay_q - 16'd1;
                    end
                end

                default: begin
                    cs_n_q  <= 1'b1;
                    sclk_q  <= 1'b0;
                    io_oe_q <= 1'b0;
                    state_q <= ST_IDLE;
                end
            endcase

            if (cache_invalidate) begin
                i_line_valid_q <= 1'b0;
                d_line_valid_q <= 1'b0;
            end
        end
    end
endmodule

// One-page programming staging buffer. The single write port and registered
// read port are enough because staging and Page Program never run together.
module m3_w25q64_page_buffer (
    input  wire        clk,
    input  wire        write_en,
    input  wire [5:0]  write_address,
    input  wire [31:0] write_data,
    input  wire        read_en,
    input  wire [5:0]  read_address,
    output reg  [31:0] read_data
);
    reg [31:0] mem_q [0:63]
        /* synthesis syn_ramstyle="block_ram" */;

    always @(posedge clk) begin
        if (write_en)
            mem_q[write_address] <= write_data;
        else if (read_en)
            read_data <= mem_q[read_address];
    end
endmodule
