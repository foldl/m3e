`timescale 1ns/1ps

// Educational CoreSight SWJ-DP subset.
//
// The block exposes separate physical SWD and JTAG pin groups so the complete
// serial behavior can be exercised in simulation. Both clocks are asynchronous
// to the system clock. Their rising edges are synchronized and edge-detected in
// the system-clock domain, which also owns all DP/AP registers and the APB
// master.
//
// Supported SWD operations:
//   DPIDR, ABORT, CTRL/STAT, SELECT, RDBUFF, and AP bank-zero accesses.
// Supported JTAG instructions:
//   IDCODE, DPACC, APACC, and BYPASS.
//
// AP accesses are intentionally one-at-a-time. An AP read that is waiting for
// APB completion returns WAIT; the host retries the same access. AP writes are
// posted and report an APB PSLVERR through CTRL/STAT.STICKYERR.
module m3_swj_dp #(
    parameter [31:0] DPIDR_VALUE  = 32'h2BA0_1477,
    parameter [31:0] IDCODE_VALUE = 32'h4BA0_0477,
    parameter [31:0] AP_IDR_VALUE = 32'h2477_0011
) (
    input  wire        clk,
    input  wire        reset_n,

    // Serial Wire Debug pins.
    input  wire        swclk,
    inout  wire        swdio,

    // JTAG pins.
    input  wire        tck,
    input  wire        tms,
    input  wire        tdi,
    output reg         tdo,

    // APB master used by the MEM-AP.
    output wire        m_apb_psel,
    output wire        m_apb_penable,
    output wire        m_apb_pwrite,
    output wire [31:0] m_apb_paddr,
    output wire [31:0] m_apb_pwdata,
    output wire [3:0]  m_apb_pstrb,
    input  wire        m_apb_pready,
    input  wire [31:0] m_apb_prdata,
    input  wire        m_apb_pslverr,

    // Integration status.
    output wire        ap_busy,

    // Temporary board-level state observation. Unused by normal integrations.
    output wire [7:0]  debug_state
);
    localparam [2:0] SWD_IDLE       = 3'd0;
    localparam [2:0] SWD_REQUEST    = 3'd1;
    localparam [2:0] SWD_TURNAROUND = 3'd2;
    localparam [2:0] SWD_ACK        = 3'd3;
    localparam [2:0] SWD_WRITE_DATA = 3'd4;
    localparam [2:0] SWD_READ_DATA  = 3'd5;
    localparam [2:0] SWD_WRITE_TURN = 3'd6;

    localparam [2:0] SWD_ACK_OK     = 3'b001;
    localparam [2:0] SWD_ACK_WAIT   = 3'b010;
    localparam [2:0] SWD_ACK_FAULT  = 3'b100;
    localparam [15:0] SWD_JTAG_TO_SWD = 16'hE79E;
    localparam [31:0] AP_BASE_VALUE = 32'hE00F_F003;
    localparam [31:0] AP_CFG_VALUE  = 32'h0000_0000;
    localparam [31:0] AP_BASE_HI_VALUE = 32'h0000_0000;

    localparam [3:0] JTAG_IDCODE = 4'h1;
    localparam [3:0] JTAG_DPACC  = 4'hA;
    localparam [3:0] JTAG_APACC  = 4'hB;
    localparam [3:0] JTAG_BYPASS = 4'hF;

    localparam [3:0] TAP_TEST_LOGIC_RESET = 4'd0;
    localparam [3:0] TAP_RUN_TEST_IDLE    = 4'd1;
    localparam [3:0] TAP_SELECT_DR        = 4'd2;
    localparam [3:0] TAP_CAPTURE_DR       = 4'd3;
    localparam [3:0] TAP_SHIFT_DR         = 4'd4;
    localparam [3:0] TAP_EXIT1_DR         = 4'd5;
    localparam [3:0] TAP_PAUSE_DR         = 4'd6;
    localparam [3:0] TAP_EXIT2_DR         = 4'd7;
    localparam [3:0] TAP_UPDATE_DR        = 4'd8;
    localparam [3:0] TAP_SELECT_IR        = 4'd9;
    localparam [3:0] TAP_CAPTURE_IR       = 4'd10;
    localparam [3:0] TAP_SHIFT_IR         = 4'd11;
    localparam [3:0] TAP_EXIT1_IR         = 4'd12;
    localparam [3:0] TAP_PAUSE_IR         = 4'd13;
    localparam [3:0] TAP_EXIT2_IR         = 4'd14;
    localparam [3:0] TAP_UPDATE_IR        = 4'd15;

    localparam [2:0] SWD_WRITE_NONE   = 3'd0;
    localparam [2:0] SWD_WRITE_ABORT  = 3'd1;
    localparam [2:0] SWD_WRITE_CTRL   = 3'd2;
    localparam [2:0] SWD_WRITE_SELECT = 3'd3;
    localparam [2:0] SWD_WRITE_AP     = 3'd4;

    // Clock and pin synchronization. Two flops are used before edge detection.
    reg swclk_meta_q;
    reg swclk_sync_q;
    reg swclk_delay_q;
    reg swdio_meta_q;
    reg swdio_sync_q;
    reg [4:0] swclk_rise_pipe_q;

    reg tck_meta_q;
    reg tck_sync_q;
    reg tck_delay_q;
    reg tms_meta_q;
    reg tms_sync_q;
    reg tdi_meta_q;
    reg tdi_sync_q;

    wire swclk_rise_raw = swclk_sync_q && !swclk_delay_q;
    wire swclk_fall_raw = !swclk_sync_q && swclk_delay_q;
    wire swclk_rise = swclk_rise_pipe_q[4];
    wire swclk_fall = swclk_fall_raw;
    // Sample SWDIO after the delayed edge so probes that change data close to
    // SWCLK still present the correct bit to the parser.
    wire swdio_sample = swdio_meta_q;
    wire tck_rise = tck_sync_q && !tck_delay_q;
    wire tck_fall = !tck_sync_q && tck_delay_q;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            swclk_meta_q <= 1'b0;
            swclk_sync_q <= 1'b0;
            swclk_delay_q <= 1'b0;
            swdio_meta_q <= 1'b0;
            swdio_sync_q <= 1'b0;
            swclk_rise_pipe_q <= 5'b0;
            tck_meta_q <= 1'b0;
            tck_sync_q <= 1'b0;
            tck_delay_q <= 1'b0;
            tms_meta_q <= 1'b0;
            tms_sync_q <= 1'b0;
            tdi_meta_q <= 1'b0;
            tdi_sync_q <= 1'b0;
        end else begin
            swclk_meta_q <= swclk;
            swclk_sync_q <= swclk_meta_q;
            swclk_delay_q <= swclk_sync_q;
            swdio_meta_q <= swdio;
            swdio_sync_q <= swdio_meta_q;
            swclk_rise_pipe_q <= {swclk_rise_pipe_q[3:0], swclk_rise_raw};
            tck_meta_q <= tck;
            tck_sync_q <= tck_meta_q;
            tck_delay_q <= tck_sync_q;
            tms_meta_q <= tms;
            tms_sync_q <= tms_meta_q;
            tdi_meta_q <= tdi;
            tdi_sync_q <= tdi_meta_q;
        end
    end

    // SWD line reset is recognized after 50 consecutive high SWDIO samples
    // while the target is not driving. The line-reset pulse is deliberately
    // separated from the serial state machine to keep the pin logic simple.
    reg [6:0] swd_line_reset_count_q;
    reg       swd_line_reset_pulse;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            swd_line_reset_count_q <= 7'b0;
            swd_line_reset_pulse   <= 1'b0;
        end else begin
            swd_line_reset_pulse <= 1'b0;

            if ((swd_phase_q == SWD_IDLE) && !swd_oe_q &&
                swclk_rise && swdio_sample) begin
                if (swd_line_reset_count_q < 7'd50) begin
                    if (swd_line_reset_count_q == 7'd49)
                        swd_line_reset_pulse <= 1'b1;
                    swd_line_reset_count_q <= swd_line_reset_count_q + 1'b1;
                end
            end else if (swclk_rise) begin
                swd_line_reset_count_q <= 7'b0;
            end
        end
    end

    // DP and MEM-AP state.
    reg [31:0] select_q;
    reg [31:0] rdbuff_q;
    reg        rdbuff_valid_q;
    reg        csyspwrup_req_q;
    reg        csyspwrup_ack_q;
    reg        cdbgpwrup_req_q;
    reg        cdbgpwrup_ack_q;
    reg        stickyerr_q;
    reg        wdataerr_q;
    reg        stickyorun_q;

    wire [31:0] ctrl_stat_value = {
        csyspwrup_ack_q,
        csyspwrup_req_q,
        cdbgpwrup_ack_q,
        cdbgpwrup_req_q,
        20'b0,
        stickyerr_q,
        wdataerr_q,
        stickyorun_q,
        5'b0
    };

    function [31:0] dp_read_value;
        input [1:0] address;
        begin
            case (address)
                2'd0: dp_read_value = DPIDR_VALUE;
                2'd1: dp_read_value = ctrl_stat_value;
                2'd2: dp_read_value = select_q;
                2'd3: dp_read_value = rdbuff_q;
                default: dp_read_value = 32'b0;
            endcase
        end
    endfunction

    // MEM-AP request source selection. The two transports are not intended to
    // be active at the same time; SWD wins if that integration error occurs.
    reg        swd_mem_req_q;
    reg        swd_mem_write_q;
    reg [1:0]  swd_mem_addr_q;
    reg [31:0] swd_mem_wdata_q;
    reg        jtag_mem_req_q;
    reg        jtag_mem_write_q;
    reg [1:0]  jtag_mem_addr_q;
    reg [31:0] jtag_mem_wdata_q;
    reg        swd_mem_ack_q;
    reg        jtag_mem_ack_q;

    wire       mem_access_req = swd_mem_req_q | jtag_mem_req_q;
    wire       mem_access_write =
        swd_mem_req_q ? swd_mem_write_q : jtag_mem_write_q;
    wire [1:0] mem_access_addr =
        swd_mem_req_q ? swd_mem_addr_q : jtag_mem_addr_q;
    wire [31:0] mem_access_wdata =
        swd_mem_req_q ? swd_mem_wdata_q : jtag_mem_wdata_q;
    wire       mem_response_ack = swd_mem_ack_q | jtag_mem_ack_q;

    wire [31:0] mem_access_rdata;
    wire        mem_response_valid;
    wire        mem_response_error;
    wire [1:0]  mem_response_addr;
    wire        mem_fault_pulse;

    m3_mem_ap #(
        .AP_IDR_VALUE(AP_IDR_VALUE)
    ) mem_ap (
        .clk(clk),
        .reset_n(reset_n),
        .access_req(mem_access_req),
        .access_write(mem_access_write),
        .access_bank(select_q[7:4]),
        .access_addr(mem_access_addr),
        .access_wdata(mem_access_wdata),
        .access_rdata(mem_access_rdata),
        .access_response_valid(mem_response_valid),
        .access_error(mem_response_error),
        .access_response_addr(mem_response_addr),
        .access_response_ack(mem_response_ack),
        .access_fault_pulse(mem_fault_pulse),
        .access_busy(ap_busy),
        .csw_q(),
        .tar_q(),
        .ap_idr(),
        .m_apb_psel(m_apb_psel),
        .m_apb_penable(m_apb_penable),
        .m_apb_pwrite(m_apb_pwrite),
        .m_apb_paddr(m_apb_paddr),
        .m_apb_pwdata(m_apb_pwdata),
        .m_apb_pstrb(m_apb_pstrb),
        .m_apb_pready(m_apb_pready),
        .m_apb_prdata(m_apb_prdata),
        .m_apb_pslverr(m_apb_pslverr)
    );

    // SWD serial state.
    reg [2:0]  swd_phase_q;
    reg        swd_oe_q;
    reg        swdio_out_q;
    reg [7:0]  swd_shift_q;
    reg [3:0]  swd_bit_count_q;
    reg [2:0]  swd_ack_q;
    reg [1:0]  swd_ack_index_q;
    reg [31:0] swd_data_q;
    reg [31:0] swd_write_data_q;
    reg        swd_write_parity_q;
    reg [5:0]  swd_data_index_q;
    reg        swd_request_ap_q;
    reg        swd_request_write_q;
    reg [1:0]  swd_request_addr_q;
    reg [2:0]  swd_write_kind_q;
    reg [1:0]  swd_write_ap_addr_q;
    reg        swd_ap_wait_q;
    reg        swd_ap_post_accepted_q;
    reg [1:0]  swd_ap_expected_addr_q;
    reg        swd_start_gate_q;
    reg        swd_ignore_next_high_q;
    reg        swd_header_ready_q;
    reg        swd_switch_check_q;
    reg        swd_switch_ignore_q;
    reg        swd_switch_seen_q;
    reg [3:0]  swd_switch_count_q;
    reg        swd_reset_high_tail_q;
    reg        swd_turnaround_done_q;

    assign swdio = swd_oe_q ? swdio_out_q : 1'bz;
    assign debug_state[7] = swd_phase_q[2];
    assign debug_state[6] = swd_phase_q[1];
    assign debug_state[5] = swd_phase_q[0];
    assign debug_state[4] = 1'b0;
    assign debug_state[3] = swd_ack_q[2];
    assign debug_state[2] = swd_ack_q[1];
    assign debug_state[1] = swd_ack_q[0];
    assign debug_state[0] = swd_reset_high_tail_q;

    wire [7:0] swd_shifted_window = {swdio_sample, swd_shift_q[7:1]};
    wire [7:0] swd_request_candidate =
        swd_header_ready_q ? swd_shift_q : swd_shifted_window;
    wire       swd_candidate_start = swd_request_candidate[0];
    wire       swd_candidate_ap = swd_request_candidate[1];
    wire       swd_candidate_write = !swd_request_candidate[2];
    wire [1:0] swd_candidate_addr =
        {swd_request_candidate[4], swd_request_candidate[3]};
    wire       swd_candidate_parity = swd_request_candidate[5];
    wire       swd_candidate_stop = swd_request_candidate[6];
    wire       swd_candidate_park = swd_request_candidate[7];
    wire       swd_request_parity_ok =
        (^{swd_candidate_ap, swd_request_candidate[2],
           swd_candidate_addr[1], swd_candidate_addr[0]}) ==
        swd_candidate_parity;
    wire swd_request_frame_valid =
        swd_candidate_start && !swd_candidate_stop && swd_candidate_park;
    wire swd_request_valid =
        swd_request_frame_valid && swd_request_parity_ok;
    wire swd_ap_bank_zero = (select_q[7:4] == 4'b0);
    wire swd_ap_bank_one = (select_q[7:4] == 4'b1);
    wire swd_ap_bank_info = (select_q[7:4] == 4'hF);
    wire swd_ap_idr_read =
        swd_candidate_ap && !swd_candidate_write &&
        (swd_candidate_addr == 2'd3) &&
        swd_ap_bank_info &&
        (select_q[31:24] == 8'b0);
    wire swd_ap_base_read =
        swd_candidate_ap && !swd_candidate_write &&
        (swd_candidate_addr == 2'd2) &&
        swd_ap_bank_info &&
        (select_q[31:24] == 8'b0);
    wire swd_ap_cfg_read =
        swd_candidate_ap && !swd_candidate_write &&
        (swd_candidate_addr == 2'd1) &&
        swd_ap_bank_info &&
        (select_q[31:24] == 8'b0);
    wire swd_ap_base_hi_read =
        swd_candidate_ap && !swd_candidate_write &&
        (swd_candidate_addr == 2'd0) &&
        swd_ap_bank_info &&
        (select_q[31:24] == 8'b0);
    wire swd_ap_info_read =
        swd_ap_idr_read || swd_ap_base_read ||
        swd_ap_cfg_read || swd_ap_base_hi_read;

    // JTAG TAP and scan state.
    reg [3:0]  tap_state_q;
    reg [3:0]  ir_q;
    reg [3:0]  ir_capture_q;
    reg [3:0]  ir_input_q;
    reg [2:0]  ir_index_q;
    reg [34:0] jtag_capture_q;
    reg [34:0] jtag_input_q;
    reg [5:0]  jtag_index_q;
    reg [31:0] jtag_read_capture_q;
    reg        jtag_read_ready_q;
    reg [1:0]  jtag_read_addr_q;
    reg        jtag_ap_wait_q;
    reg [1:0]  jtag_ap_expected_addr_q;

    // This is the single sequential owner of the transport state and all DP
    // and MEM-AP control registers.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            select_q                 <= 32'b0;
            rdbuff_q                 <= 32'b0;
            rdbuff_valid_q           <= 1'b0;
            csyspwrup_req_q          <= 1'b0;
            csyspwrup_ack_q          <= 1'b0;
            cdbgpwrup_req_q          <= 1'b0;
            cdbgpwrup_ack_q          <= 1'b0;
            stickyerr_q              <= 1'b0;
            wdataerr_q               <= 1'b0;
            stickyorun_q             <= 1'b0;

            swd_mem_req_q            <= 1'b0;
            swd_mem_write_q          <= 1'b0;
            swd_mem_addr_q           <= 2'b0;
            swd_mem_wdata_q          <= 32'b0;
            jtag_mem_req_q           <= 1'b0;
            jtag_mem_write_q         <= 1'b0;
            jtag_mem_addr_q          <= 2'b0;
            jtag_mem_wdata_q         <= 32'b0;
            swd_mem_ack_q            <= 1'b0;
            jtag_mem_ack_q           <= 1'b0;

            swd_phase_q              <= SWD_IDLE;
            swd_oe_q                 <= 1'b0;
            swdio_out_q              <= 1'b0;
            swd_shift_q              <= 8'b0;
            swd_bit_count_q          <= 4'b0;
            swd_ack_q                <= SWD_ACK_FAULT;
            swd_ack_index_q          <= 2'b0;
            swd_data_q               <= 32'b0;
            swd_write_data_q         <= 32'b0;
            swd_write_parity_q       <= 1'b0;
            swd_data_index_q         <= 6'b0;
            swd_request_ap_q         <= 1'b0;
            swd_request_write_q      <= 1'b0;
            swd_request_addr_q       <= 2'b0;
            swd_write_kind_q         <= SWD_WRITE_NONE;
            swd_write_ap_addr_q      <= 2'b0;
            swd_ap_wait_q            <= 1'b0;
            swd_ap_post_accepted_q   <= 1'b0;
            swd_ap_expected_addr_q   <= 2'b0;
            swd_start_gate_q         <= 1'b1;
            swd_ignore_next_high_q   <= 1'b0;
            swd_header_ready_q       <= 1'b0;
            swd_switch_check_q       <= 1'b0;
            swd_switch_ignore_q      <= 1'b0;
            swd_switch_seen_q        <= 1'b0;
            swd_switch_count_q       <= 4'b0;
            swd_reset_high_tail_q    <= 1'b0;
            swd_turnaround_done_q    <= 1'b0;

            tap_state_q              <= TAP_TEST_LOGIC_RESET;
            ir_q                     <= JTAG_IDCODE;
            ir_capture_q             <= 4'h1;
            ir_input_q               <= 4'b0;
            ir_index_q               <= 3'b0;
            jtag_capture_q           <= 35'b0;
            jtag_input_q             <= 35'b0;
            jtag_index_q             <= 6'b0;
            jtag_read_capture_q      <= 32'b0;
            jtag_read_ready_q        <= 1'b0;
            jtag_read_addr_q         <= 2'b0;
            jtag_ap_wait_q           <= 1'b0;
            jtag_ap_expected_addr_q  <= 2'b0;
            tdo                      <= 1'b0;
        end else begin
            swd_mem_req_q  <= 1'b0;
            jtag_mem_req_q <= 1'b0;
            swd_mem_ack_q  <= 1'b0;
            jtag_mem_ack_q <= 1'b0;

            // APB errors update architectural DP status independently of
            // whether the failing transaction was a read or posted write.
            if (mem_fault_pulse)
                stickyerr_q <= 1'b1;

            // SWD line reset abandons serial framing and the current AP read
            // wait, but preserves power state and sticky status.
            if (swd_line_reset_pulse) begin
                if (mem_response_valid)
                    swd_mem_ack_q <= 1'b1;
                swd_phase_q            <= SWD_IDLE;
                swd_oe_q               <= 1'b0;
                swd_bit_count_q        <= 4'b0;
                swd_write_kind_q       <= SWD_WRITE_NONE;
                swd_ap_wait_q          <= 1'b0;
                swd_ap_post_accepted_q <= 1'b0;
                swd_start_gate_q       <= 1'b1;
                swd_ignore_next_high_q <= 1'b0;
                swd_header_ready_q     <= 1'b0;
                swd_switch_check_q     <= !swd_switch_seen_q;
                swd_switch_ignore_q    <= 1'b0;
                swd_switch_count_q     <= 4'b0;
                swd_reset_high_tail_q  <= 1'b1;
                swd_turnaround_done_q  <= 1'b0;
                swd_shift_q            <= 8'b0;
            end

            // -----------------------------------------------------------------
            // SWD pin-domain event, replayed in the system-clock domain.
            // -----------------------------------------------------------------
            if (swclk_rise && !swd_line_reset_pulse) begin
                case (swd_phase_q)
                    SWD_IDLE: begin
                        swd_oe_q <= 1'b0;
                        if (swd_reset_high_tail_q) begin
                            swd_shift_q        <= 8'b0;
                            swd_bit_count_q    <= 4'b0;
                            swd_header_ready_q <= 1'b0;
                            if (!swdio_sample) begin
                                // The first low after reset is the wire
                                // delimiter, not a request bit. It is also the
                                // first bit of the JTAG-to-SWD switch code.
                                swd_reset_high_tail_q <= 1'b0;
                                swd_start_gate_q <= 1'b0;
                                if (swd_switch_check_q)
                                    swd_switch_count_q <= 4'd1;
                            end
                        end else if (swd_switch_ignore_q) begin
                            swd_shift_q             <= 8'b0;
                            swd_switch_count_q      <= 4'b0;
                        end else if (swd_switch_check_q) begin
                            if (swdio_sample ==
                                SWD_JTAG_TO_SWD[swd_switch_count_q]) begin
                                if (swd_switch_count_q == 4'd15) begin
                                    swd_switch_check_q  <= 1'b0;
                                    swd_switch_ignore_q <= 1'b1;
                                    swd_switch_seen_q   <= 1'b1;
                                    swd_switch_count_q  <= 4'b0;
                                    swd_shift_q         <= 8'b0;
                                end else begin
                                    swd_switch_count_q <=
                                        swd_switch_count_q + 1'b1;
                                end
                            end else begin
                                swd_switch_check_q <= 1'b0;
                                swd_switch_count_q <= 4'b0;
                                if ((swd_switch_count_q == 4'd2) &&
                                    !swdio_sample) begin
                                    // This was an idle-low followed by a
                                    // request: start=1, APnDP=0.
                                    swd_shift_q     <= 8'b0000_0001;
                                    swd_bit_count_q <= 4'd2;
                                    swd_phase_q     <= SWD_REQUEST;
                                end else begin
                                    swd_shift_q <=
                                        swdio_sample ? {1'b1, 7'b0} : 8'b0;
                                end
                            end
                        end else if (swd_ignore_next_high_q) begin
                            // After target-driven read/ACK data, the first
                            // high clock is the host turnaround. A host that
                            // starts its next request immediately follows
                            // with a high start bit on the next clock.
                            swd_ignore_next_high_q <= 1'b0;
                            swd_start_gate_q <= 1'b0;
                            swd_shift_q <= 8'b0;
                            swd_bit_count_q <= 4'b0;
                            swd_header_ready_q <= 1'b0;
                        end else if (swd_start_gate_q) begin
                            swd_shift_q        <= 8'b0;
                            swd_bit_count_q    <= 4'b0;
                            swd_header_ready_q <= 1'b0;
                            if (!swdio_sample) begin
                                swd_start_gate_q <= 1'b0;
                            end
                        end else if (swdio_sample) begin
                            swd_shift_q        <= 8'b0000_0001;
                            swd_bit_count_q    <= 4'd1;
                            swd_header_ready_q <= 1'b0;
                            swd_start_gate_q   <= 1'b1;
                            swd_phase_q        <= SWD_REQUEST;
                        end else begin
                            swd_shift_q     <= 8'b0;
                            swd_bit_count_q <= 4'b0;
                        end
                    end

                    SWD_REQUEST: begin
                        if (!swd_header_ready_q &&
                            swd_bit_count_q < 4'd7) begin
                            swd_shift_q[swd_bit_count_q[2:0]] <=
                                swdio_sample;
                            swd_bit_count_q <= swd_bit_count_q + 1'b1;
                        end else if (!swd_header_ready_q) begin
                            swd_shift_q[7]     <= swdio_sample;
                            swd_header_ready_q <= 1'b1;
                        end else begin
                            swd_header_ready_q  <= 1'b0;
                            swd_request_ap_q    <= swd_candidate_ap;
                            swd_request_write_q <= swd_candidate_write;
                            swd_request_addr_q  <= swd_candidate_addr;
                            swd_ack_index_q     <= 2'b0;
                            swd_data_index_q    <= 6'b0;
                            swd_write_kind_q    <= SWD_WRITE_NONE;
                            swd_oe_q            <= 1'b0;

                            if (!swd_request_valid) begin
                                // A malformed request, including a bad parity
                                // bit, receives no ACK. Return to idle and
                                // resynchronize on the next low-to-high start.
                                swd_shift_q          <= 8'b0;
                                swd_bit_count_q      <= 4'b0;
                                swd_start_gate_q     <= 1'b1;
                                swd_turnaround_done_q <= 1'b0;
                                swd_phase_q          <= SWD_IDLE;
                            end else if (!swd_candidate_ap) begin
                                swd_turnaround_done_q <= 1'b1;
                                swd_phase_q <= SWD_TURNAROUND;
                                case (swd_candidate_addr)
                                    2'd0: begin
                                        swd_ack_q <= SWD_ACK_OK;
                                        if (swd_candidate_write)
                                            swd_write_kind_q <=
                                                SWD_WRITE_ABORT;
                                        else
                                            swd_data_q <= DPIDR_VALUE;
                                    end

                                    2'd1: begin
                                        swd_ack_q <= SWD_ACK_OK;
                                        if (swd_candidate_write)
                                            swd_write_kind_q <=
                                                SWD_WRITE_CTRL;
                                        else
                                            swd_data_q <= ctrl_stat_value;
                                    end

                                    2'd2: begin
                                        swd_ack_q <= SWD_ACK_OK;
                                        if (swd_candidate_write)
                                            swd_write_kind_q <=
                                                SWD_WRITE_SELECT;
                                        else
                                            swd_data_q <= select_q;
                                    end

                                    default: begin
                                        if (swd_candidate_write) begin
                                            swd_ack_q <= SWD_ACK_FAULT;
                                        end else begin
                                            swd_ack_q <= SWD_ACK_OK;
                                            // RDBUFF drains the final posted AP
                                            // read and returns its completed
                                            // result.
                                            swd_data_q <=
                                                (swd_ap_wait_q &&
                                                 mem_response_valid &&
                                                 (mem_response_addr ==
                                                  swd_ap_expected_addr_q)) ?
                                                mem_access_rdata : rdbuff_q;
                                            if (swd_ap_wait_q &&
                                                mem_response_valid &&
                                                (mem_response_addr ==
                                                 swd_ap_expected_addr_q)) begin
                                                rdbuff_q <= mem_access_rdata;
                                                rdbuff_valid_q <= 1'b1;
                                                swd_mem_ack_q <= 1'b1;
                                                swd_ap_wait_q <= 1'b0;
                                                swd_ap_post_accepted_q <= 1'b0;
                                                swd_ap_expected_addr_q <= 2'b0;
                                                if (mem_response_error)
                                                    stickyerr_q <= 1'b1;
                                            end
                                        end
                                    end
                                endcase
                            end else if ((select_q[31:24] != 8'b0) ||
                                         (!swd_ap_bank_zero &&
                                          !swd_ap_bank_one &&
                                          !swd_ap_bank_info) ||
                                         (swd_ap_bank_zero &&
                                          (swd_candidate_addr == 2'd2))) begin
                                swd_turnaround_done_q <= 1'b1;
                                swd_phase_q <= SWD_TURNAROUND;
                                swd_ack_q   <= SWD_ACK_FAULT;
                                stickyerr_q <= 1'b1;
                                rdbuff_q <= 32'b0;
                                rdbuff_valid_q <= 1'b1;
                            end else if (swd_ap_info_read) begin
                                swd_turnaround_done_q <= 1'b1;
                                swd_phase_q <= SWD_TURNAROUND;
                                swd_ack_q  <= SWD_ACK_OK;
                                if (swd_ap_idr_read) begin
                                    swd_data_q <= AP_IDR_VALUE;
                                    rdbuff_q <= AP_IDR_VALUE;
                                end else if (swd_ap_base_read) begin
                                    swd_data_q <= AP_BASE_VALUE;
                                    rdbuff_q <= AP_BASE_VALUE;
                                end else if (swd_ap_cfg_read) begin
                                    swd_data_q <= AP_CFG_VALUE;
                                    rdbuff_q <= AP_CFG_VALUE;
                                end else begin
                                    swd_data_q <= AP_BASE_HI_VALUE;
                                    rdbuff_q <= AP_BASE_HI_VALUE;
                                end
                                rdbuff_valid_q <= 1'b1;
                            end else if (swd_ap_bank_info) begin
                                swd_turnaround_done_q <= 1'b1;
                                swd_phase_q <= SWD_TURNAROUND;
                                swd_ack_q   <= SWD_ACK_FAULT;
                                stickyerr_q <= 1'b1;
                            end else if (swd_candidate_write) begin
                                swd_turnaround_done_q <= 1'b1;
                                swd_phase_q <= SWD_TURNAROUND;
                                if (ap_busy || swd_ap_wait_q ||
                                    mem_response_valid) begin
                                    if (swd_ap_wait_q &&
                                        mem_response_valid &&
                                        (mem_response_addr ==
                                         swd_ap_expected_addr_q)) begin
                                        // A host may continue with a write
                                        // without explicitly draining RDBUFF.
                                        // Discard the completed posted read so
                                        // the write cannot deadlock behind it.
                                        swd_ack_q <= SWD_ACK_OK;
                                        swd_write_kind_q <= SWD_WRITE_AP;
                                        swd_write_ap_addr_q <=
                                            swd_candidate_addr;
                                        swd_mem_ack_q <= 1'b1;
                                        swd_ap_wait_q <= 1'b0;
                                        swd_ap_post_accepted_q <= 1'b0;
                                        swd_ap_expected_addr_q <= 2'b0;
                                    end else begin
                                        swd_ack_q <= SWD_ACK_WAIT;
                                    end
                                end else begin
                                    swd_ack_q             <= SWD_ACK_OK;
                                    swd_write_kind_q      <= SWD_WRITE_AP;
                                    swd_write_ap_addr_q   <=
                                        swd_candidate_addr;
                                end
                            end else begin
                                swd_turnaround_done_q <= 1'b1;
                                swd_phase_q <= SWD_TURNAROUND;
                                if (swd_ap_wait_q &&
                                    mem_response_valid &&
                                    (mem_response_addr ==
                                     swd_ap_expected_addr_q)) begin
                                    // AP reads are posted. Preserve the first
                                    // completed result for the next logical AP
                                    // read, then consume it while posting the
                                    // following read. This is the sequence used
                                    // by CMSIS-DAP block reads.
                                    swd_ack_q  <= SWD_ACK_OK;
                                    swd_data_q <= mem_access_rdata;
                                    if (!swd_ap_post_accepted_q) begin
                                        swd_ap_post_accepted_q <= 1'b1;
                                    end else begin
                                        rdbuff_q <= mem_access_rdata;
                                        rdbuff_valid_q <= 1'b1;
                                        swd_mem_ack_q <= 1'b1;
                                        if (mem_response_error)
                                            stickyerr_q <= 1'b1;
                                        swd_mem_req_q <= 1'b1;
                                        swd_mem_write_q <= 1'b0;
                                        swd_mem_addr_q <=
                                            swd_candidate_addr;
                                        swd_ap_wait_q <= 1'b1;
                                        swd_ap_expected_addr_q <=
                                            swd_candidate_addr;
                                    end
                                end else if (swd_ap_wait_q ||
                                             ap_busy ||
                                             mem_response_valid) begin
                                    swd_ack_q <= SWD_ACK_WAIT;
                                end else begin
                                    swd_ack_q <= SWD_ACK_WAIT;
                                    swd_mem_req_q <= 1'b1;
                                    swd_mem_write_q <= 1'b0;
                                    swd_mem_addr_q <= swd_candidate_addr;
                                    swd_ap_wait_q <= 1'b1;
                                    swd_ap_expected_addr_q <=
                                        swd_candidate_addr;
                                end
                            end

                            // Recover from a stale AP response before a new
                            // request. The host is expected to replay WAIT.
                            if (swd_ap_wait_q && mem_response_valid &&
                                !swd_candidate_write &&
                                swd_candidate_ap &&
                                (mem_response_addr !=
                                 swd_ap_expected_addr_q)) begin
                                swd_ack_q <= SWD_ACK_WAIT;
                            end
                        end
                    end

                    SWD_TURNAROUND: begin
                        // Target-directed phases advance on SWCLK falling
                        // edges so the value is stable before the host's next
                        // rising-edge sample.
                    end

                    SWD_ACK: begin
                        // ACK bits advance on the falling edge.
                    end

                    SWD_WRITE_DATA: begin
                        if (swd_data_index_q < 6'd32) begin
                            swd_write_data_q[swd_data_index_q[4:0]] <=
                                swdio_sample;
                            swd_data_index_q <= swd_data_index_q + 1'b1;
                        end else if (swd_data_index_q == 6'd32) begin
                            swd_write_parity_q <= swdio_sample;
                            swd_data_index_q <= 6'd33;
                            if (^{swd_write_data_q, swdio_sample})
                                wdataerr_q <= 1'b1;
                            else begin
                                case (swd_write_kind_q)
                                    SWD_WRITE_ABORT: begin
                                        if (swd_write_data_q[0] ||
                                            swd_write_data_q[2])
                                            stickyerr_q <= 1'b0;
                                        if (swd_write_data_q[0] ||
                                            swd_write_data_q[3])
                                            wdataerr_q <= 1'b0;
                                        if (swd_write_data_q[0] ||
                                            swd_write_data_q[4])
                                            stickyorun_q <= 1'b0;
                                    end

                                    SWD_WRITE_CTRL: begin
                                        csyspwrup_req_q <=
                                            swd_write_data_q[30];
                                        csyspwrup_ack_q <=
                                            swd_write_data_q[30];
                                        cdbgpwrup_req_q <=
                                            swd_write_data_q[28];
                                        cdbgpwrup_ack_q <=
                                            swd_write_data_q[28];
                                    end

                                    SWD_WRITE_SELECT:
                                        select_q <= swd_write_data_q;

                                    SWD_WRITE_AP: begin
                                        swd_mem_req_q <= 1'b1;
                                        swd_mem_write_q <= 1'b1;
                                        swd_mem_addr_q <=
                                            swd_write_ap_addr_q;
                                        swd_mem_wdata_q <=
                                            swd_write_data_q;
                                    end

                                    default: begin end
                                endcase
                            end
                            swd_write_kind_q <= SWD_WRITE_NONE;
                            swd_oe_q <= 1'b0;
                            swd_start_gate_q <= 1'b0;
                            swd_phase_q <= SWD_IDLE;
                            swd_shift_q <= 8'b0;
                        end
                    end

                    SWD_WRITE_TURN: begin
                        // Host turnaround between ACK and WDATA.
                    end

                    SWD_READ_DATA: begin
                        // Read data advances on the falling edge.
                    end

                    default: begin
                        swd_oe_q    <= 1'b0;
                        swd_phase_q <= SWD_IDLE;
                    end
                endcase
            end

            if (swclk_fall) begin
                case (swd_phase_q)
                    SWD_TURNAROUND: begin
                        if (!swd_turnaround_done_q) begin
                            // CMSIS-DAP owns a complete turnaround cycle before
                            // sampling the first target-directed ACK bit.
                            swd_turnaround_done_q <= 1'b1;
                        end else begin
                            swd_oe_q <= 1'b1;
                            swdio_out_q <= swd_ack_q[0];
                            swd_ack_index_q <= 2'b0;
                            swd_phase_q <= SWD_ACK;
                        end
                    end

                    SWD_ACK: begin
                        case (swd_ack_index_q)
                            2'd0: begin
                                swdio_out_q <= swd_ack_q[1];
                                swd_ack_index_q <= 2'd1;
                            end
                            2'd1: begin
                                swdio_out_q <= swd_ack_q[2];
                                swd_ack_index_q <= 2'd2;
                            end
                            default: begin
                                if (swd_ack_q == SWD_ACK_OK) begin
                                    if (swd_request_write_q) begin
                                        swd_oe_q <= 1'b0;
                                        swd_data_index_q <= 6'b0;
                                        swd_phase_q <= SWD_WRITE_TURN;
                                    end else begin
                                        swdio_out_q <= swd_data_q[0];
                                        swd_data_index_q <= 6'b0;
                                        swd_phase_q <= SWD_READ_DATA;
                                    end
                                end else begin
                                    swd_oe_q <= 1'b0;
                                    swd_ignore_next_high_q <= 1'b1;
                                    swd_phase_q <= SWD_IDLE;
                                    swd_shift_q <= 8'b0;
                                end
                            end
                        endcase
                    end

                    SWD_READ_DATA: begin
                        if (swd_data_index_q < 6'd31) begin
                            swdio_out_q <=
                                swd_data_q[swd_data_index_q[4:0] + 1'b1];
                            swd_data_index_q <= swd_data_index_q + 1'b1;
                        end else if (swd_data_index_q == 6'd31) begin
                            swdio_out_q <= ^swd_data_q;
                            swd_data_index_q <= 6'd32;
                        end else begin
                            swd_oe_q <= 1'b0;
                            swd_ignore_next_high_q <= 1'b1;
                            swd_phase_q <= SWD_IDLE;
                            swd_shift_q <= 8'b0;
                        end
                    end

                    SWD_WRITE_TURN: begin
                        swd_phase_q <= SWD_WRITE_DATA;
                    end

                    default: begin end
                endcase
            end

            // -----------------------------------------------------------------
            // JTAG TAP. TMS/TDI are sampled on the synchronized TCK rising
            // edge; TDO is updated on the synchronized falling edge.
            // -----------------------------------------------------------------
            if (tck_fall) begin
                if (tap_state_q == TAP_SHIFT_DR)
                    tdo <= jtag_capture_q[jtag_index_q];
                else if (tap_state_q == TAP_SHIFT_IR)
                    tdo <= ir_capture_q[ir_index_q[1:0]];
                else
                    tdo <= 1'b0;
            end

            if (tck_rise) begin
                case (tap_state_q)
                    TAP_TEST_LOGIC_RESET: begin
                        ir_q <= JTAG_IDCODE;
                        tap_state_q <= tms_sync_q ?
                            TAP_TEST_LOGIC_RESET : TAP_RUN_TEST_IDLE;
                    end

                    TAP_RUN_TEST_IDLE:
                        tap_state_q <= tms_sync_q ?
                            TAP_SELECT_DR : TAP_RUN_TEST_IDLE;

                    TAP_SELECT_DR:
                        tap_state_q <= tms_sync_q ?
                            TAP_SELECT_IR : TAP_CAPTURE_DR;

                    TAP_CAPTURE_DR: begin
                        jtag_index_q  <= 6'b0;
                        jtag_input_q  <= 35'b0;
                        if (!tms_sync_q) begin
                            case (ir_q)
                                JTAG_IDCODE:
                                    jtag_capture_q <=
                                        {3'b0, IDCODE_VALUE};
                                JTAG_DPACC, JTAG_APACC:
                                    jtag_capture_q <=
                                        {3'b0, jtag_read_capture_q};
                                default:
                                    jtag_capture_q <= 35'b0;
                            endcase
                            tap_state_q <= TAP_SHIFT_DR;
                        end else begin
                            tap_state_q <= TAP_EXIT1_DR;
                        end
                    end

                    TAP_SHIFT_DR: begin
                        if (jtag_index_q < 6'd35)
                            jtag_input_q[jtag_index_q] <= tdi_sync_q;
                        if (jtag_index_q < 6'd35)
                            jtag_index_q <= jtag_index_q + 1'b1;
                        tap_state_q <= tms_sync_q ?
                            TAP_EXIT1_DR : TAP_SHIFT_DR;
                    end

                    TAP_EXIT1_DR:
                        tap_state_q <= tms_sync_q ?
                            TAP_UPDATE_DR : TAP_PAUSE_DR;

                    TAP_PAUSE_DR:
                        tap_state_q <= tms_sync_q ?
                            TAP_EXIT2_DR : TAP_PAUSE_DR;

                    TAP_EXIT2_DR:
                        tap_state_q <= tms_sync_q ?
                            TAP_UPDATE_DR : TAP_SHIFT_DR;

                    TAP_UPDATE_DR: begin
                        if (ir_q == JTAG_DPACC) begin
                            if (jtag_input_q[32]) begin
                                if (jtag_read_ready_q &&
                                    (jtag_read_addr_q ==
                                     jtag_input_q[34:33])) begin
                                    jtag_read_ready_q <= 1'b0;
                                end else begin
                                    jtag_read_capture_q <=
                                        dp_read_value(jtag_input_q[34:33]);
                                    jtag_read_ready_q <= 1'b1;
                                    jtag_read_addr_q <=
                                        jtag_input_q[34:33];
                                end
                            end else begin
                                case (jtag_input_q[34:33])
                                    2'd0: begin
                                        if (jtag_input_q[0] ||
                                            jtag_input_q[2])
                                            stickyerr_q <= 1'b0;
                                        if (jtag_input_q[0] ||
                                            jtag_input_q[3])
                                            wdataerr_q <= 1'b0;
                                        if (jtag_input_q[0] ||
                                            jtag_input_q[4])
                                            stickyorun_q <= 1'b0;
                                    end

                                    2'd1: begin
                                        csyspwrup_req_q <=
                                            jtag_input_q[30];
                                        csyspwrup_ack_q <=
                                            jtag_input_q[30];
                                        cdbgpwrup_req_q <=
                                            jtag_input_q[28];
                                        cdbgpwrup_ack_q <=
                                            jtag_input_q[28];
                                    end

                                    2'd2:
                                        select_q <= jtag_input_q[31:0];

                                    default: begin
                                        stickyerr_q <= 1'b1;
                                    end
                                endcase
                            end
                        end else if (ir_q == JTAG_APACC) begin
                            if ((select_q[31:24] != 8'b0) ||
                                ((select_q[7:4] != 4'b0) &&
                                 !(jtag_input_q[32] &&
                                   (jtag_input_q[34:33] == 2'd3) &&
                                   (select_q[7:4] == 4'hF))) ||
                                (jtag_input_q[34:33] == 2'd2)) begin
                                stickyerr_q <= 1'b1;
                                jtag_read_ready_q <= 1'b0;
                            end else if (jtag_input_q[32] &&
                                         (jtag_input_q[34:33] == 2'd3) &&
                                         (select_q[7:4] == 4'hF)) begin
                                if (jtag_read_ready_q &&
                                    (jtag_read_addr_q == 2'd3)) begin
                                    jtag_read_ready_q <= 1'b0;
                                end else begin
                                    jtag_read_capture_q <= AP_IDR_VALUE;
                                    jtag_read_addr_q <= 2'd3;
                                    jtag_read_ready_q <= 1'b1;
                                end
                            end else if (jtag_input_q[32]) begin
                                if (jtag_read_ready_q &&
                                    (jtag_read_addr_q ==
                                     jtag_input_q[34:33])) begin
                                    jtag_read_ready_q <= 1'b0;
                                end else if (jtag_ap_wait_q ||
                                             ap_busy ||
                                             mem_response_valid) begin
                                    stickyorun_q <= 1'b1;
                                end else begin
                                    jtag_mem_req_q <= 1'b1;
                                    jtag_mem_write_q <= 1'b0;
                                    jtag_mem_addr_q <=
                                        jtag_input_q[34:33];
                                    jtag_ap_wait_q <= 1'b1;
                                    jtag_ap_expected_addr_q <=
                                        jtag_input_q[34:33];
                                end
                            end else begin
                                if (ap_busy || jtag_ap_wait_q ||
                                    mem_response_valid) begin
                                    stickyorun_q <= 1'b1;
                                end else begin
                                    jtag_mem_req_q <= 1'b1;
                                    jtag_mem_write_q <= 1'b1;
                                    jtag_mem_addr_q <=
                                        jtag_input_q[34:33];
                                    jtag_mem_wdata_q <=
                                        jtag_input_q[31:0];
                                end
                            end
                        end
                        tap_state_q <= tms_sync_q ?
                            TAP_SELECT_DR : TAP_RUN_TEST_IDLE;
                    end

                    TAP_SELECT_IR:
                        tap_state_q <= tms_sync_q ?
                            TAP_TEST_LOGIC_RESET : TAP_CAPTURE_IR;

                    TAP_CAPTURE_IR: begin
                        ir_capture_q <= 4'h1;
                        ir_input_q   <= 4'b0;
                        ir_index_q   <= 3'b0;
                        if (!tms_sync_q)
                            tap_state_q <= TAP_SHIFT_IR;
                        else
                            tap_state_q <= TAP_EXIT1_IR;
                    end

                    TAP_SHIFT_IR: begin
                        if (ir_index_q < 3'd4)
                            ir_input_q[ir_index_q[1:0]] <= tdi_sync_q;
                        if (ir_index_q < 3'd4)
                            ir_index_q <= ir_index_q + 1'b1;
                        tap_state_q <= tms_sync_q ?
                            TAP_EXIT1_IR : TAP_SHIFT_IR;
                    end

                    TAP_EXIT1_IR:
                        tap_state_q <= tms_sync_q ?
                            TAP_UPDATE_IR : TAP_PAUSE_IR;

                    TAP_PAUSE_IR:
                        tap_state_q <= tms_sync_q ?
                            TAP_EXIT2_IR : TAP_PAUSE_IR;

                    TAP_EXIT2_IR:
                        tap_state_q <= tms_sync_q ?
                            TAP_UPDATE_IR : TAP_SHIFT_IR;

                    TAP_UPDATE_IR: begin
                        if (ir_input_q == 4'h0)
                            ir_q <= JTAG_IDCODE;
                        else
                            ir_q <= ir_input_q;
                        tap_state_q <= tms_sync_q ?
                            TAP_SELECT_DR : TAP_RUN_TEST_IDLE;
                    end

                    default:
                        tap_state_q <= TAP_TEST_LOGIC_RESET;
                endcase
            end

            // Consume an AP read response requested by the JTAG path. The
            // following DPACC/APACC scan captures this value and then consumes
            // the ready flag without issuing another AP transaction.
            if (jtag_ap_wait_q && mem_response_valid &&
                (mem_response_addr == jtag_ap_expected_addr_q)) begin
                jtag_read_capture_q <= mem_access_rdata;
                jtag_read_addr_q <= jtag_ap_expected_addr_q;
                jtag_read_ready_q <= 1'b1;
                jtag_ap_wait_q <= 1'b0;
                jtag_mem_ack_q <= 1'b1;
                if (mem_response_error)
                    stickyerr_q <= 1'b1;
            end
        end
    end
endmodule
