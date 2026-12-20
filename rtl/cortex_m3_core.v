`include "cortex_m3_defs.vh"
`timescale 1ns/1ps

// Educational ARMv7-M Cortex-M3-compatible integer core.
//
// The pipeline deliberately favors readability over ARM's exact cycle timing:
// Fetch, Decode, and Execute are logical stages, while memory and divide
// operations use explicit completion cycles. Every memory request obeys the
// ready/error handshake documented in docs/ARCHITECTURE.md.
module cortex_m3_core #(
    parameter ENABLE_MPU = 1,
    parameter ENABLE_DEBUG = 1,
    parameter ENABLE_TRACE = 1
) (
    input  wire        clk,
    input  wire        reset_n,

    output wire        instr_req,
    output wire [31:0] instr_addr,
    input  wire [31:0] instr_rdata,
    input  wire        instr_ready,
    input  wire        instr_error,

    output wire        data_req,
    output wire        data_we,
    output wire [31:0] data_addr,
    output wire [31:0] data_wdata,
    output wire [3:0]  data_wstrb,
    input  wire [31:0] data_rdata,
    input  wire        data_ready,
    input  wire        data_error,

    input  wire [15:0] irq,
    input  wire        event_in,

    // Halting-debug control and architectural register-transfer channel.
    input  wire        debug_halt_request,
    input  wire        debug_resume_request,
    input  wire        debug_step_request,
    input  wire        debug_reg_access_valid,
    input  wire        debug_reg_access_write,
    input  wire [6:0]  debug_reg_selector,
    input  wire [31:0] debug_reg_write_data,
    input  wire        debug_enable,
    input  wire        debug_trace_enable,
    input  wire [10:0] debug_vector_catch,

    // External debugger access to the system-debug and SCS PPB windows.
    input  wire        debug_ppb_psel,
    input  wire        debug_ppb_penable,
    input  wire        debug_ppb_pwrite,
    input  wire [31:0] debug_ppb_paddr,
    input  wire [31:0] debug_ppb_pwdata,
    input  wire [3:0]  debug_ppb_pstrb,
    output wire        debug_ppb_pready,
    output wire [31:0] debug_ppb_prdata,
    output wire        debug_ppb_pslverr,

    output wire        sleep,
    output wire        lockup,
    output wire        fault,
    output wire        core_halted,
    output wire [31:0] program_counter,
    output wire        core_retired,
    output wire        core_reg_ready,
    output wire [31:0] core_reg_read_data,

    // Compact debug and trace event boundary.
    output wire        debug_event_valid,
    output wire [2:0]  debug_event_kind,
    output wire [31:0] debug_event_pc,
    output wire [31:0] debug_event_address,
    output wire [31:0] debug_event_data,
    output wire        trace_valid,
    input  wire        trace_ready,
    output wire [2:0]  trace_kind,
    output wire [31:0] trace_pc,
    output wire [31:0] trace_address,
    output wire [31:0] trace_data,
    output wire [8:0]  trace_exception,

    // Memory attributes and cache enables for the SoC wrapper.
    output wire        instr_cacheable,
    output wire        data_cacheable,
    output wire        data_bufferable,
    output wire        data_shareable,
    output wire        icache_enable,
    output wire        dcache_enable,
    // One-cycle pulse for AIRCR.SYSRESETREQ/VECTRESET. This resets only the
    // processor/SCS domain, so the SoC uses it to invalidate caches that are
    // otherwise reset by the board-level reset.
    output wire        processor_reset
);
`include "cortex_m3_encoding.vh"

    // Main instruction-boundary controller.
    localparam [4:0] CORE_READY       = 5'd0;
    localparam [4:0] CORE_MEMORY      = 5'd1;
    localparam [4:0] CORE_MEMORY_WB   = 5'd2;
    localparam [4:0] CORE_MULTI_SCAN  = 5'd3;
    localparam [4:0] CORE_MULTI_WAIT  = 5'd4;
    localparam [4:0] CORE_MULTI_WB    = 5'd5;
    localparam [4:0] CORE_DIVIDE      = 5'd6;
    localparam [4:0] CORE_LONG_ACC    = 5'd7;
    localparam [4:0] CORE_LONG_LOW    = 5'd8;
    localparam [4:0] CORE_LONG_HIGH   = 5'd9;
    localparam [4:0] CORE_LOCKUP      = 5'd10;
    localparam [4:0] CORE_EXC_STACK_START = 5'd11;
    localparam [4:0] CORE_EXC_STACK_WAIT  = 5'd12;
    localparam [4:0] CORE_EXC_VECTOR      = 5'd13;
    localparam [4:0] CORE_EXC_UNSTACK_START = 5'd14;
    localparam [4:0] CORE_EXC_UNSTACK_WAIT  = 5'd15;
    localparam [4:0] CORE_DUAL_FIRST  = 5'd16;
    localparam [4:0] CORE_DUAL_SECOND = 5'd17;
    localparam [4:0] CORE_DUAL_WB     = 5'd18;

    localparam [1:0] BOOT_SP          = 2'd0;
    localparam [1:0] BOOT_PC          = 2'd1;
    localparam [1:0] BOOT_RUN         = 2'd2;

    localparam [2:0] DEBUG_EVENT_FPB        = 3'd1;
    localparam [2:0] DEBUG_EVENT_DWT        = 3'd2;
    localparam [2:0] DEBUG_EVENT_HARDFAULT  = 3'd3;
    localparam [2:0] DEBUG_EVENT_MEMMANAGE  = 3'd4;
    localparam [2:0] DEBUG_EVENT_RESET      = 3'd5;

    reg [4:0]  core_state_q;
    reg [1:0]  boot_phase_q;
    reg [31:0] architectural_pc_q;
    reg [31:0] reset_vector_q;
    wire       scs_sysresetreq;
    wire       scs_vectreset;
    wire       scs_processor_reset;
    wire       execution_reset_n =
        reset_n && !scs_processor_reset;
    reg [8:0]  exception_number_q;
    reg [8:0]  exception_priority_q;
    reg [3:0]  exception_frame_index_q;
    reg [31:0] exception_frame_pointer_q;
    reg [31:0] exception_return_pc_q;
    reg [31:0] exception_saved_xpsr_q;
    reg [31:0] exception_return_value_q;
    reg [31:0] exception_restore_pc_q;
    reg [31:0] exception_restore_xpsr_q;
    reg        exception_return_to_handler_q;
    reg        exception_return_to_psp_q;
    reg        exception_return_aligned_q;
    reg [31:0] fault_return_pc_q;

    reg        exception_select_valid;
    reg [8:0]  exception_select_number;
    reg [8:0]  exception_select_priority;
    reg [8:0]  current_execution_priority;
    reg        exception_irq_tree_valid [0:30];
    reg [8:0]  exception_irq_tree_priority [0:30];
    reg [4:0]  exception_irq_tree_number [0:30];
    reg        exception_normal_tree_valid [0:6];
    reg [8:0]  exception_normal_tree_priority [0:6];
    reg [4:0]  exception_normal_tree_number [0:6];
    integer    exception_tree_index;

    // Declared before the priority helper functions so strict simulators do
    // not reject forward references to SCS outputs.
    wire [31:0]  scs_shpr1;
    wire [31:0]  scs_shpr2;
    wire [31:0]  scs_shpr3;
    wire [2:0]   scs_priority_group;
    wire [127:0] scs_irq_priorities;
    wire [8:0]   current_exception;
    wire         scs_nmi_pending;
    wire         scs_hardfault_pending;
    wire         scs_memfault_pending;
    wire         scs_svcall_pending;
    wire         scs_pendsv_pending;
    wire         scs_systick_pending;
    wire [15:0]  scs_enabled_irq;
    wire [15:0]  scs_pending_irq;
    wire [15:0]  scs_active_irq;
    reg [31:0]   primask_q;
    reg [31:0]   faultmask_q;
    reg [31:0]   basepri_q;
    reg [7:0]    control_q;

    function [8:0] exception_priority_of;
        input [8:0] exception_number;
        reg [7:0] raw_priority;
        begin
            case (exception_number)
                9'd2:     raw_priority = 8'd0;  // NMI
                9'd3:     raw_priority = 8'd1;  // HardFault
                9'd4:     raw_priority = scs_shpr1[7:0];
                9'd5:     raw_priority = scs_shpr1[15:8];
                9'd6:     raw_priority = scs_shpr1[23:16];
                9'd11:    raw_priority = scs_shpr2[31:24];
                9'd14:    raw_priority = scs_shpr3[23:16];
                9'd15:    raw_priority = scs_shpr3[31:24];
                default:  raw_priority = (exception_number >= 9'd16)
                                       ? scs_irq_priorities[
                                           ((exception_number - 9'd16) * 8)
                                           +: 8]
                                       : 8'hFF;
            endcase

            // Fixed-priority NMI/HardFault are above every configurable
            // priority, including software priority zero.
            if (exception_number <= 9'd3)
                exception_priority_of = raw_priority;
            else if (raw_priority < 8'd2)
                exception_priority_of = 9'd2;
            else
                exception_priority_of = {1'b0, raw_priority};
        end
    endfunction

    wire [7:0] exception_group_mask =
        8'hFF << (scs_priority_group + 3'd1);

    function [8:0] exception_group_priority_of;
        input [8:0] exception_number;
        reg [7:0] raw_priority;
        reg [8:0] ungrouped_priority;
        begin
            case (exception_number)
                9'd2:     raw_priority = 8'd0;
                9'd3:     raw_priority = 8'd1;
                9'd4:     raw_priority = scs_shpr1[7:0];
                9'd5:     raw_priority = scs_shpr1[15:8];
                9'd6:     raw_priority = scs_shpr1[23:16];
                9'd11:    raw_priority = scs_shpr2[31:24];
                9'd14:    raw_priority = scs_shpr3[23:16];
                9'd15:    raw_priority = scs_shpr3[31:24];
                default:  raw_priority = (exception_number >= 9'd16)
                                       ? scs_irq_priorities[
                                           ((exception_number - 9'd16) * 8)
                                           +: 8]
                                       : 8'hFF;
            endcase
            if (exception_number <= 9'd3)
                ungrouped_priority = raw_priority;
            else if (raw_priority < 8'd2)
                ungrouped_priority = 9'd2;
            else
                ungrouped_priority = {1'b0, raw_priority};
            if (exception_number <= 9'd3)
                exception_group_priority_of = ungrouped_priority;
            else
                exception_group_priority_of =
                    {1'b0, ungrouped_priority[7:0] & exception_group_mask};
        end
    endfunction

    wire [8:0] memfault_ungrouped_priority =
        (scs_shpr1[7:0] < 8'd2)
        ? 9'd2 : {1'b0, scs_shpr1[7:0]};
    wire [8:0] memfault_priority =
        {1'b0, (memfault_ungrouped_priority[7:0] &
                exception_group_mask)};
    reg [8:0] memfault_execution_priority;

    always @* begin
        current_execution_priority = (current_exception == 9'b0)
                                   ? 9'd256
                                   : exception_group_priority_of(
                                         current_exception);
    end

    always @* begin
        memfault_execution_priority = current_execution_priority;
        if (primask_q[0] && (memfault_execution_priority > 9'd0))
            memfault_execution_priority = 9'd0;
        if (basepri_q[7:0] != 8'd0) begin
            if ({1'b0, (basepri_q[7:0] & exception_group_mask)} <
                memfault_execution_priority)
                memfault_execution_priority =
                    {1'b0, (basepri_q[7:0] & exception_group_mask)};
        end
        if (faultmask_q[0])
            memfault_execution_priority = 9'd1;
    end

    // Choose the highest-priority eligible pending exception at an
    // instruction boundary. Lower numeric priorities win.
    always @* begin
        exception_select_valid = 1'b0;
        exception_select_number = 9'b0;
        exception_select_priority = 9'd256;

        // A balanced tournament tree limits interrupt priority selection to
        // four comparator levels. The left subtree wins ties, preserving the
        // original ascending-index scan behavior.
        for (exception_tree_index = 0;
             exception_tree_index < 16;
             exception_tree_index = exception_tree_index + 1) begin
            exception_irq_tree_valid[exception_tree_index] =
                scs_enabled_irq[exception_tree_index] &&
                scs_pending_irq[exception_tree_index] &&
                !scs_active_irq[exception_tree_index] &&
                ((basepri_q[7:0] == 8'b0) ||
                 (exception_group_priority_of(
                      9'd16 + exception_tree_index) <
                  {1'b0,
                   (basepri_q[7:0] & exception_group_mask)}));
            exception_irq_tree_priority[exception_tree_index] =
                exception_group_priority_of(
                    9'd16 + exception_tree_index);
            exception_irq_tree_number[exception_tree_index] =
                5'd16 + exception_tree_index;
        end

        for (exception_tree_index = 0;
             exception_tree_index < 8;
             exception_tree_index = exception_tree_index + 1) begin
            if (exception_irq_tree_valid[exception_tree_index * 2] &&
                (!exception_irq_tree_valid[exception_tree_index * 2 + 1] ||
                 (exception_irq_tree_priority[exception_tree_index * 2] <=
                  exception_irq_tree_priority[
                      exception_tree_index * 2 + 1]))) begin
                exception_irq_tree_valid[16 + exception_tree_index] = 1'b1;
                exception_irq_tree_priority[16 + exception_tree_index] =
                    exception_irq_tree_priority[exception_tree_index * 2];
                exception_irq_tree_number[16 + exception_tree_index] =
                    exception_irq_tree_number[exception_tree_index * 2];
            end else begin
                exception_irq_tree_valid[16 + exception_tree_index] =
                    exception_irq_tree_valid[
                        exception_tree_index * 2 + 1];
                exception_irq_tree_priority[16 + exception_tree_index] =
                    exception_irq_tree_priority[
                        exception_tree_index * 2 + 1];
                exception_irq_tree_number[16 + exception_tree_index] =
                    exception_irq_tree_number[
                        exception_tree_index * 2 + 1];
            end
        end

        for (exception_tree_index = 0;
             exception_tree_index < 4;
             exception_tree_index = exception_tree_index + 1) begin
            if (exception_irq_tree_valid[16 + exception_tree_index * 2] &&
                (!exception_irq_tree_valid[
                      16 + exception_tree_index * 2 + 1] ||
                 (exception_irq_tree_priority[
                      16 + exception_tree_index * 2] <=
                  exception_irq_tree_priority[
                      16 + exception_tree_index * 2 + 1]))) begin
                exception_irq_tree_valid[24 + exception_tree_index] = 1'b1;
                exception_irq_tree_priority[24 + exception_tree_index] =
                    exception_irq_tree_priority[
                        16 + exception_tree_index * 2];
                exception_irq_tree_number[24 + exception_tree_index] =
                    exception_irq_tree_number[
                        16 + exception_tree_index * 2];
            end else begin
                exception_irq_tree_valid[24 + exception_tree_index] =
                    exception_irq_tree_valid[
                        16 + exception_tree_index * 2 + 1];
                exception_irq_tree_priority[24 + exception_tree_index] =
                    exception_irq_tree_priority[
                        16 + exception_tree_index * 2 + 1];
                exception_irq_tree_number[24 + exception_tree_index] =
                    exception_irq_tree_number[
                        16 + exception_tree_index * 2 + 1];
            end
        end

        for (exception_tree_index = 0;
             exception_tree_index < 2;
             exception_tree_index = exception_tree_index + 1) begin
            if (exception_irq_tree_valid[24 + exception_tree_index * 2] &&
                (!exception_irq_tree_valid[
                      24 + exception_tree_index * 2 + 1] ||
                 (exception_irq_tree_priority[
                      24 + exception_tree_index * 2] <=
                  exception_irq_tree_priority[
                      24 + exception_tree_index * 2 + 1]))) begin
                exception_irq_tree_valid[28 + exception_tree_index] = 1'b1;
                exception_irq_tree_priority[28 + exception_tree_index] =
                    exception_irq_tree_priority[
                        24 + exception_tree_index * 2];
                exception_irq_tree_number[28 + exception_tree_index] =
                    exception_irq_tree_number[
                        24 + exception_tree_index * 2];
            end else begin
                exception_irq_tree_valid[28 + exception_tree_index] =
                    exception_irq_tree_valid[
                        24 + exception_tree_index * 2 + 1];
                exception_irq_tree_priority[28 + exception_tree_index] =
                    exception_irq_tree_priority[
                        24 + exception_tree_index * 2 + 1];
                exception_irq_tree_number[28 + exception_tree_index] =
                    exception_irq_tree_number[
                        24 + exception_tree_index * 2 + 1];
            end
        end

        if (exception_irq_tree_valid[28] &&
            (!exception_irq_tree_valid[29] ||
             (exception_irq_tree_priority[28] <=
              exception_irq_tree_priority[29]))) begin
            exception_irq_tree_valid[30] = 1'b1;
            exception_irq_tree_priority[30] =
                exception_irq_tree_priority[28];
            exception_irq_tree_number[30] =
                exception_irq_tree_number[28];
        end else begin
            exception_irq_tree_valid[30] =
                exception_irq_tree_valid[29];
            exception_irq_tree_priority[30] =
                exception_irq_tree_priority[29];
            exception_irq_tree_number[30] =
                exception_irq_tree_number[29];
        end

        // Fixed exceptions use the same tournament structure. Node order
        // preserves the previous MemManage, SVC, PendSV, SysTick tie break.
        exception_normal_tree_valid[0] =
            scs_memfault_pending &&
            (memfault_priority < memfault_execution_priority);
        exception_normal_tree_priority[0] = memfault_priority;
        exception_normal_tree_number[0] = 5'd4;

        exception_normal_tree_valid[1] =
            scs_svcall_pending &&
            ((basepri_q[7:0] == 8'b0) ||
             (exception_group_priority_of(9'd11) <
              {1'b0, (basepri_q[7:0] & exception_group_mask)}));
        exception_normal_tree_priority[1] =
            exception_group_priority_of(9'd11);
        exception_normal_tree_number[1] = 5'd11;

        exception_normal_tree_valid[2] =
            scs_pendsv_pending &&
            ((basepri_q[7:0] == 8'b0) ||
             (exception_group_priority_of(9'd14) <
              {1'b0, (basepri_q[7:0] & exception_group_mask)}));
        exception_normal_tree_priority[2] =
            exception_group_priority_of(9'd14);
        exception_normal_tree_number[2] = 5'd14;

        exception_normal_tree_valid[3] =
            scs_systick_pending &&
            ((basepri_q[7:0] == 8'b0) ||
             (exception_group_priority_of(9'd15) <
              {1'b0, (basepri_q[7:0] & exception_group_mask)}));
        exception_normal_tree_priority[3] =
            exception_group_priority_of(9'd15);
        exception_normal_tree_number[3] = 5'd15;

        if (exception_normal_tree_valid[0] &&
            (!exception_normal_tree_valid[1] ||
             (exception_normal_tree_priority[0] <=
              exception_normal_tree_priority[1]))) begin
            exception_normal_tree_valid[4] = 1'b1;
            exception_normal_tree_priority[4] =
                exception_normal_tree_priority[0];
            exception_normal_tree_number[4] =
                exception_normal_tree_number[0];
        end else begin
            exception_normal_tree_valid[4] =
                exception_normal_tree_valid[1];
            exception_normal_tree_priority[4] =
                exception_normal_tree_priority[1];
            exception_normal_tree_number[4] =
                exception_normal_tree_number[1];
        end

        if (exception_normal_tree_valid[2] &&
            (!exception_normal_tree_valid[3] ||
             (exception_normal_tree_priority[2] <=
              exception_normal_tree_priority[3]))) begin
            exception_normal_tree_valid[5] = 1'b1;
            exception_normal_tree_priority[5] =
                exception_normal_tree_priority[2];
            exception_normal_tree_number[5] =
                exception_normal_tree_number[2];
        end else begin
            exception_normal_tree_valid[5] =
                exception_normal_tree_valid[3];
            exception_normal_tree_priority[5] =
                exception_normal_tree_priority[3];
            exception_normal_tree_number[5] =
                exception_normal_tree_number[3];
        end

        if (exception_normal_tree_valid[4] &&
            (!exception_normal_tree_valid[5] ||
             (exception_normal_tree_priority[4] <=
              exception_normal_tree_priority[5]))) begin
            exception_normal_tree_valid[6] = 1'b1;
            exception_normal_tree_priority[6] =
                exception_normal_tree_priority[4];
            exception_normal_tree_number[6] =
                exception_normal_tree_number[4];
        end else begin
            exception_normal_tree_valid[6] =
                exception_normal_tree_valid[5];
            exception_normal_tree_priority[6] =
                exception_normal_tree_priority[5];
            exception_normal_tree_number[6] =
                exception_normal_tree_number[5];
        end

        if (scs_nmi_pending) begin
            exception_select_number = 9'd2;
            exception_select_priority = 9'd0;
        end else if (scs_hardfault_pending && !faultmask_q[0]) begin
            exception_select_number = 9'd3;
            exception_select_priority = 9'd1;
        end else if (!faultmask_q[0] && !primask_q[0]) begin
            if (exception_normal_tree_valid[6]) begin
                exception_select_number =
                    {4'b0, exception_normal_tree_number[6]};
                exception_select_priority =
                    exception_normal_tree_priority[6];
            end
            if (exception_irq_tree_valid[30] &&
                (exception_irq_tree_priority[30] <
                 exception_select_priority)) begin
                exception_select_number =
                    {4'b0, exception_irq_tree_number[30]};
                exception_select_priority =
                    exception_irq_tree_priority[30];
            end
        end

        if ((exception_select_number != 9'b0) &&
            (exception_select_priority < current_execution_priority))
            exception_select_valid = 1'b1;
    end

    // Fetch unit interface.
    wire        fetch_instr_req;
    wire [31:0] fetch_instr_addr;
    wire        fetch_redirect_valid;
    wire [31:0] fetch_redirect_addr;
    wire        instruction_accept;
    wire        fetch_request_first;
    wire        instruction_valid;
    wire [31:0] instruction_pc;
    wire [15:0] instruction_hw1;
    wire [15:0] instruction_hw2;
    wire        instruction_is_32bit;
    wire        fetch_error;

    // Decoder interface.
    wire [1:0]  dec_len;
    wire        dec_is_32bit;
    wire [5:0]  dec_op_group;
    wire [7:0]  dec_sub_op;
    wire        dec_illegal;
    wire        dec_unpredictable;
    wire        dec_unsupported;
    wire [3:0]  dec_rd;
    wire [3:0]  dec_rn;
    wire [3:0]  dec_rm;
    wire [3:0]  dec_rs;
    wire [3:0]  dec_ra;
    wire [3:0]  dec_rt2;
    wire [15:0] dec_reglist;
    wire [31:0] dec_imm32;
    wire        dec_imm_valid;
    wire        dec_add_offset;
    wire [1:0]  dec_shift_type;
    wire [5:0]  dec_shift_amount;
    wire        dec_shift_by_reg;
    wire        dec_setflags;
    wire        dec_invert_a;
    wire        dec_invert_b;
    wire        dec_reg_write;
    wire        dec_offset_is_register;
    wire [3:0]  dec_condition;
    wire        dec_condition_valid;
    wire [2:0]  dec_branch_kind;
    wire        dec_branch_link;
    wire        dec_branch_exchange;
    wire        dec_branch_table_halfword;
    wire        dec_is_load;
    wire        dec_is_store;
    wire        dec_is_multiple;
    wire        dec_is_dual;
    wire        dec_is_exclusive;
    wire        dec_mem_unprivileged;
    wire        dec_mem_signed;
    wire [1:0]  dec_mem_size;
    wire [1:0]  dec_address_mode;
    wire        dec_pre_index;
    wire        dec_post_index;
    wire        dec_writeback;
    wire        dec_literal_base;
    wire [7:0]  dec_system_operation;
    wire [7:0]  dec_special_register;
    wire [3:0]  dec_barrier_option;
    wire [3:0]  dec_it_mask;
    wire [3:0]  dec_it_first_condition;
    wire [4:0]  dec_bitfield_lsb;
    wire [4:0]  dec_bitfield_width;
    wire        dec_multiply_signed;
    wire        dec_multiply_accumulate;
    wire        dec_saturate_unsigned;
    wire        dec_result_is_64bit;

    m3_fetch_unit fetch_unit (
        .clk(clk),
        .reset_n(execution_reset_n),
        .instr_req(fetch_instr_req),
        .instr_addr(fetch_instr_addr),
        .instr_rdata(instr_rdata),
        .instr_ready(instr_ready),
        .instr_error(instr_error),
        .redirect_valid(fetch_redirect_valid),
        .redirect_addr(fetch_redirect_addr),
        .instruction_accept(instruction_accept),
        .request_first(fetch_request_first),
        .instruction_valid(instruction_valid),
        .instruction_pc(instruction_pc),
        .instruction_hw1(instruction_hw1),
        .instruction_hw2(instruction_hw2),
        .instruction_is_32bit(instruction_is_32bit),
        .fetch_error(fetch_error)
    );

    m3_decoder decoder (
        .instr_hw1(instruction_hw1),
        .instr_hw2(instruction_hw2),
        .instr_len(dec_len),
        .is_32bit(dec_is_32bit),
        .op_group(dec_op_group),
        .sub_op(dec_sub_op),
        .illegal(dec_illegal),
        .unpredictable(dec_unpredictable),
        .unsupported(dec_unsupported),
        .rd(dec_rd),
        .rn(dec_rn),
        .rm(dec_rm),
        .rs(dec_rs),
        .ra(dec_ra),
        .rt2(dec_rt2),
        .reglist(dec_reglist),
        .imm32(dec_imm32),
        .imm_valid(dec_imm_valid),
        .add_offset(dec_add_offset),
        .shift_type(dec_shift_type),
        .shift_amount(dec_shift_amount),
        .shift_by_reg(dec_shift_by_reg),
        .setflags(dec_setflags),
        .invert_operand_a(dec_invert_a),
        .invert_operand_b(dec_invert_b),
        .reg_write(dec_reg_write),
        .offset_is_register(dec_offset_is_register),
        .condition(dec_condition),
        .condition_valid(dec_condition_valid),
        .branch_kind(dec_branch_kind),
        .branch_link(dec_branch_link),
        .branch_exchange(dec_branch_exchange),
        .branch_table_halfword(dec_branch_table_halfword),
        .is_load(dec_is_load),
        .is_store(dec_is_store),
        .is_multiple(dec_is_multiple),
        .is_dual(dec_is_dual),
        .is_exclusive(dec_is_exclusive),
        .mem_unprivileged(dec_mem_unprivileged),
        .mem_signed(dec_mem_signed),
        .mem_size(dec_mem_size),
        .address_mode(dec_address_mode),
        .pre_index(dec_pre_index),
        .post_index(dec_post_index),
        .writeback(dec_writeback),
        .literal_base(dec_literal_base),
        .system_operation(dec_system_operation),
        .special_register(dec_special_register),
        .barrier_option(dec_barrier_option),
        .it_mask(dec_it_mask),
        .it_first_condition(dec_it_first_condition),
        .bitfield_lsb(dec_bitfield_lsb),
        .bitfield_width(dec_bitfield_width),
        .multiply_signed(dec_multiply_signed),
        .multiply_accumulate(dec_multiply_accumulate),
        .saturate_unsigned(dec_saturate_unsigned),
        .result_is_64bit(dec_result_is_64bit)
    );

    reg        event_q;
    reg        sleep_q;
    reg        fault_q;
    reg        lockup_q;
    reg        debug_halted_q;
    reg        debug_halt_pending_q;
    reg        debug_step_active_q;
    reg        debug_step_waiting_q;
    reg        debug_enable_active;
    reg        debug_trace_enable_active;
    reg        trace_ready_active;
    reg [10:0] debug_vector_catch_active;
    integer    debug_catch_index;

    // An omitted debug input is high-impedance in older direct-core benches.
    // Treat it as deasserted so those benches retain their previous behavior.
    always @* begin
        debug_enable_active = 1'b0;
        if (debug_enable)
            debug_enable_active = 1'b1;
        debug_trace_enable_active = 1'b0;
        if (debug_trace_enable)
            debug_trace_enable_active = 1'b1;
        trace_ready_active = 1'b0;
        if (trace_ready)
            trace_ready_active = 1'b1;
        debug_vector_catch_active = 11'b0;
        for (debug_catch_index = 0;
             debug_catch_index < 11;
             debug_catch_index = debug_catch_index + 1) begin
            if (debug_vector_catch[debug_catch_index])
                debug_vector_catch_active[debug_catch_index] = 1'b1;
        end
    end

    wire       debug_event_raw;
    wire       debug_event_halt;
    wire       debug_register_transfer =
        debug_halted_q && debug_reg_access_valid;
    wire       debug_register_write =
        debug_register_transfer && debug_reg_access_write;
    wire       debug_write_pc =
        debug_register_write && (debug_reg_selector == 7'h0F);
    wire       debug_write_xpsr =
        debug_register_write && (debug_reg_selector == 7'h10);
    wire       debug_write_special =
        debug_register_write && (debug_reg_selector == 7'h14);
    wire       psr_debug_write = debug_write_xpsr;
    wire       debug_instruction_allowed =
        !debug_halted_q && !debug_halt_pending_q &&
        !debug_step_waiting_q && !debug_halt_request &&
        !debug_step_request && !debug_event_halt;
    wire       debug_blocks_execution =
        debug_halted_q || debug_halt_pending_q ||
        debug_step_waiting_q || debug_halt_request ||
        debug_step_request || debug_event_halt;

    wire flag_n;
    wire flag_z;
    wire flag_c;
    wire flag_v;
    wire flag_q;
    wire [7:0] it_state;
    wire       thumb_state;
    wire [31:0] xpsr_value;

    wire it_condition_passed;
    wire in_it_block;
    wire last_in_it_block;
    wire [7:0] next_it_state;
    wire [3:0] it_current_condition;

    wire psr_alu_flags_write;
    wire [4:0] alu_flags_nzcvq;
    wire psr_msr_apsr_write;
    wire [31:0] psr_msr_apsr_value;
    wire psr_it_write;
    wire [7:0] psr_it_value;
    wire psr_it_clear;
    wire psr_exception_entry;
    wire [8:0] psr_exception_number;
    wire psr_exception_return;
    wire [31:0] psr_returned_xpsr;
    wire psr_thumb_clear;

    m3_it_state it_helper (
        .it_state(it_state),
        .flag_n(flag_n),
        .flag_z(flag_z),
        .flag_c(flag_c),
        .flag_v(flag_v),
        .current_condition(it_current_condition),
        .in_it_block(in_it_block),
        .last_in_it_block(last_in_it_block),
        .condition_passed(it_condition_passed),
        .next_it_state(next_it_state)
    );

    m3_psr psr (
        .clk(clk),
        .reset_n(execution_reset_n),
        .alu_flags_write(psr_alu_flags_write),
        .alu_flags_nzcvq(alu_flags_nzcvq),
        .msr_apsr_write(psr_msr_apsr_write),
        .msr_apsr_value(psr_msr_apsr_value),
        .it_write(psr_it_write),
        .it_value(psr_it_value),
        .it_clear(psr_it_clear),
        .exception_entry(psr_exception_entry),
        .exception_number(psr_exception_number),
        .exception_thumb_state(bus_read_data[0]),
        .exception_return(psr_exception_return),
        .returned_xpsr(psr_returned_xpsr),
        .thumb_clear(psr_thumb_clear),
        .debug_write(psr_debug_write),
        .debug_value(debug_reg_write_data),
        .flag_n(flag_n),
        .flag_z(flag_z),
        .flag_c(flag_c),
        .flag_v(flag_v),
        .flag_q(flag_q),
        .current_exception(current_exception),
        .it_state(it_state),
        .thumb_state(thumb_state),
        .xpsr_value(xpsr_value)
    );

    // System Control Space and interrupt primitives.
    wire        scs_write_enable;
    wire [11:0] scs_offset;
    wire [31:0] scs_write_data;
    wire [3:0]  scs_write_strobes;
    wire [31:0] scs_read_data;
    wire [31:0] scs_vtor;
    wire [31:0] scs_shcsr;
    wire [31:0] scs_cfsr;
    wire [31:0] scs_ccr;
    wire [31:0] system_debug_read_data;
    wire        dwt_watchpoint_request;
    wire [31:0] dwt_watchpoint_pc;
    wire        dwt_event_valid;
    wire [2:0]  dwt_event_kind;
    wire [31:0] dwt_event_pc;
    wire [31:0] dwt_event_address;
    wire [31:0] dwt_event_data;
    wire        fpb_breakpoint_valid;
    wire [31:0] fpb_breakpoint_address;
    wire        fpb_remap_valid;
    wire [31:0] fpb_remap_address;
    wire        scs_sleeponexit;
    wire        scs_sleepdeep;
    wire [23:0] scs_systick_current;
    wire        scs_exception_enter;
    wire [8:0]  scs_exception_enter_number;
    wire        scs_exception_exit;
    wire [8:0]  scs_exception_exit_number;
    wire        scs_svcall_set;
    wire        scs_hardfault_set;
    wire [31:0] scs_cfsr_set;
    wire [31:0] scs_hfsr_set;
    wire        scs_memfault_set;
    wire [31:0] scs_mmfar_set_value;
    wire        scs_mmfar_set_valid;
    wire        scs_mmfar_valid_clear;

    m3_scs system_control (
        .clk(clk),
        .reset_n(reset_n),
        .irq(irq),
        .write_enable(scs_write_enable),
        .register_offset(scs_offset),
        .write_data(scs_write_data),
        .write_strobes(scs_write_strobes),
        .read_data(scs_read_data),
        .current_exception(current_exception),
        .exception_enter_enable(scs_exception_enter),
        .exception_enter_number(scs_exception_enter_number),
        .exception_exit_enable(scs_exception_exit),
        .exception_exit_number(scs_exception_exit_number),
        .svcall_set(scs_svcall_set),
        .hardfault_set(scs_hardfault_set),
        .cfsr_set(scs_cfsr_set),
        .hfsr_set(scs_hfsr_set),
        .memfault_set(scs_memfault_set),
        .mmfar_set_value(scs_mmfar_set_value),
        .mmfar_set_valid(scs_mmfar_set_valid),
        .mmfar_valid_clear(scs_mmfar_valid_clear),
        .vtor(scs_vtor),
        .shpr1(scs_shpr1),
        .shpr2(scs_shpr2),
        .shpr3(scs_shpr3),
        .shcsr(scs_shcsr),
        .cfsr(scs_cfsr),
        .ccr(scs_ccr),
        .priority_group(scs_priority_group),
        .nmi_pending(scs_nmi_pending),
        .hardfault_pending(scs_hardfault_pending),
        .memfault_pending(scs_memfault_pending),
        .svcall_pending(scs_svcall_pending),
        .pendsv_pending(scs_pendsv_pending),
        .systick_pending(scs_systick_pending),
        .enabled_irq(scs_enabled_irq),
        .pending_irq(scs_pending_irq),
        .active_irq(scs_active_irq),
        .irq_priority_flat(scs_irq_priorities),
        .sysresetreq(scs_sysresetreq),
        .vectreset(scs_vectreset),
        .processor_reset(scs_processor_reset),
        .sleeponexit(scs_sleeponexit),
        .sleepdeep(scs_sleepdeep),
        .systick_current(scs_systick_current)
    );

    wire [3:0]  rf_read_a;
    wire [3:0]  rf_read_b;
    wire [3:0]  rf_read_c;
    wire [3:0]  rf_read_d;
    wire [31:0] rf_data_a;
    wire [31:0] rf_data_b;
    wire [31:0] rf_data_c;
    wire [31:0] rf_data_d;
    wire [31:0] pc_as_gpr;
    wire [31:0] active_sp;
    wire [31:0] sp_main_value;
    wire [31:0] sp_process_value;
    wire        rf_write_enable;
    wire [3:0]  rf_write_addr;
    wire [31:0] rf_write_data;
    wire        rf_sp_bank_override;
    wire        rf_sp_bank_override_process;

    m3_regfile regfile (
        .clk(clk),
        .reset_n(execution_reset_n),
        .read_addr_a(rf_read_a),
        .read_addr_b(rf_read_b),
        .read_addr_c(rf_read_c),
        .read_addr_d(rf_read_d),
        .read_data_a(rf_data_a),
        .read_data_b(rf_data_b),
        .read_data_c(rf_data_c),
        .read_data_d(rf_data_d),
        .write_enable(rf_write_enable),
        .write_addr(rf_write_addr),
        .write_data(rf_write_data),
        .use_process_sp(control_q[1] && (current_exception == 9'b0)),
        .sp_bank_override(rf_sp_bank_override),
        .sp_bank_override_process(rf_sp_bank_override_process),
        .pc_value(pc_as_gpr),
        .active_sp(active_sp),
        .sp_main(sp_main_value),
        .sp_process(sp_process_value)
    );

    assign core_halted = debug_halted_q;
    assign core_reg_ready = debug_register_transfer;
    assign core_retired = debug_instruction_retired_q;
    assign processor_reset = scs_processor_reset;

    assign rf_sp_bank_override =
        debug_register_write &&
        ((debug_reg_selector == 7'h11) ||
         (debug_reg_selector == 7'h12));
    assign rf_sp_bank_override_process =
        debug_reg_selector == 7'h12;

    reg [31:0] debug_register_read_comb;
    always @* begin
        case (debug_reg_selector)
            7'h00, 7'h01, 7'h02, 7'h03, 7'h04,
            7'h05, 7'h06, 7'h07, 7'h08, 7'h09,
            7'h0A, 7'h0B, 7'h0C, 7'h0E:
                debug_register_read_comb = rf_data_a;
            7'h0D: debug_register_read_comb = active_sp;
            7'h0F: debug_register_read_comb = architectural_pc_q;
            7'h10: debug_register_read_comb = xpsr_value;
            7'h11: debug_register_read_comb = sp_main_value;
            7'h12: debug_register_read_comb = sp_process_value;
            7'h14: debug_register_read_comb = {
                control_q, faultmask_q[7:0], basepri_q[7:0],
                primask_q[7:0]
            };
            default: debug_register_read_comb = 32'b0;
        endcase
    end
    assign core_reg_read_data = debug_register_read_comb;

    wire        alu_shift_enable;
    wire [1:0]  alu_shift_type;
    wire [5:0]  alu_shift_amount;
    wire        alu_shift_rrx;
    wire [4:0]  alu_operation;
    wire [31:0] alu_operand_a;
    wire [31:0] alu_operand_b;
    wire        alu_invert_a;
    wire        alu_invert_b;
    wire [31:0] alu_result;
    wire [31:0] alu_shifted_value;
    wire        alu_shifted_carry;

    m3_alu alu (
        .operand_a(alu_operand_a),
        .operand_b(alu_operand_b),
        .alu_operation(alu_operation),
        .invert_operand_a(alu_invert_a),
        .invert_operand_b(alu_invert_b),
        .carry_in(flag_c),
        .shift_enable(alu_shift_enable),
        .shift_type(alu_shift_type),
        .shift_amount(alu_shift_amount),
        .shift_rrx(alu_shift_rrx),
        .current_flags_nzcvq({flag_n, flag_z, flag_c, flag_v, flag_q}),
        .result(alu_result),
        .shifted_value(alu_shifted_value),
        .shifted_carry(alu_shifted_carry),
        .flags_nzcvq(alu_flags_nzcvq)
    );

    wire [63:0] multiplier_result;
    wire [31:0] multiplier_result_low;
    wire [31:0] multiplier_result_high;

    m3_multiplier multiplier (
        .operand_a(rf_data_a),
        .operand_b(rf_data_b),
        .signed_mode(dec_multiply_signed),
        .accumulate(|dec_sub_op && dec_multiply_accumulate),
        .subtract_accumulator(dec_sub_op == M3_SUB_MLS),
        .accumulator_low(rf_data_c),
        .accumulator_high(rf_data_d),
        .product_low(),
        .product_high(),
        .product(),
        .result_low(multiplier_result_low),
        .result_high(multiplier_result_high),
        .result(multiplier_result)
    );

    wire div_start;
    wire div_busy;
    wire div_done;
    wire [31:0] div_quotient;

    m3_divider divider (
        .clk(clk),
        .reset_n(execution_reset_n),
        .start(div_start),
        .signed_mode(dec_multiply_signed),
        .numerator(rf_data_a),
        .denominator(rf_data_b),
        .busy(div_busy),
        .done(div_done),
        .quotient(div_quotient),
        .remainder(),
        .divide_by_zero(),
        .signed_overflow()
    );

    wire        bus_start;
    wire [31:0] bus_address;
    wire        bus_write_enable;
    wire [31:0] bus_write_data;
    wire [1:0]  bus_access_size;
    wire        bus_busy;
    wire        bus_done;
    wire        bus_error;
    wire [31:0] bus_read_data;

    m3_bus_controller data_bus (
        .clk(clk),
        .reset_n(execution_reset_n),
        .start(bus_start),
        .address(bus_address),
        .write_enable(bus_write_enable),
        .write_data(bus_write_data),
        .access_size(bus_access_size),
        .busy(bus_busy),
        .done(bus_done),
        .error(bus_error),
        .read_data(bus_read_data),
        .bus_req(data_req),
        .bus_we(data_we),
        .bus_addr(data_addr),
        .bus_wdata(data_wdata),
        .bus_wstrb(data_wstrb),
        .bus_rdata(data_rdata),
        .bus_ready(data_ready),
        .bus_error(data_error)
    );

    function [31:0] reverse_bytes;
        input [31:0] value;
        begin
            reverse_bytes = {value[7:0], value[15:8],
                             value[23:16], value[31:24]};
        end
    endfunction

    function [31:0] reverse_bits;
        input [31:0] value;
        integer bit_number;
        begin
            for (bit_number = 0; bit_number < 32;
                 bit_number = bit_number + 1)
                reverse_bits[31 - bit_number] = value[bit_number];
        end
    endfunction

    function [5:0] count_leading_zeros;
        input [31:0] value;
        integer bit_number;
        reg found;
        begin
            count_leading_zeros = 6'd32;
            found = 1'b0;
            for (bit_number = 31; bit_number >= 0;
                 bit_number = bit_number - 1) begin
                if (!found && value[bit_number]) begin
                    count_leading_zeros = 31 - bit_number;
                    found = 1'b1;
                end
            end
        end
    endfunction

    function [4:0] count_register_list;
        input [15:0] register_list;
        integer bit_number;
        begin
            count_register_list = 5'd0;
            for (bit_number = 0; bit_number < 16;
                 bit_number = bit_number + 1)
                count_register_list =
                    count_register_list + register_list[bit_number];
        end
    endfunction

    function condition_is_true;
        input [3:0] condition;
        input n;
        input z;
        input c;
        input v;
        reg base;
        begin
            case (condition[3:1])
                3'b000: base = z;
                3'b001: base = c;
                3'b010: base = n;
                3'b011: base = v;
                3'b100: base = c && !z;
                3'b101: base = (n == v);
                3'b110: base = (n == v) && !z;
                default: base = 1'b1;
            endcase
            condition_is_true = (condition[0] && condition != 4'b1111)
                              ? !base
                              : base;
        end
    endfunction

    // Execution state captured when the instruction leaves Decode.
    reg [3:0]  ex_rd_q;
    reg [3:0]  ex_rn_q;
    reg        ex_mem_signed_q;
    reg [1:0]  ex_mem_size_q;
    reg        ex_writeback_q;
    reg        ex_is_exclusive_q;
    reg [31:0] mem_address_q;
    reg [31:0] mem_wb_value_q;
    reg        mem_is_load_q;
    reg        mem_branch_table_q;
    reg        mem_tbh_q;

    reg [15:0] multi_reglist_q;
    reg [4:0]  multi_index_q;
    reg [3:0]  multi_base_q;
    reg [4:0]  multi_count_q;
    reg [31:0] multi_address_q;
    reg [31:0] multi_start_address_q;
    reg [31:0] multi_original_base_q;
    reg [1:0]  multi_address_mode_q;
    reg        multi_is_load_q;
    reg        multi_writeback_q;
    reg [31:0] multi_pc_value_q;
    reg        multi_pc_load_q;

    reg [31:0] dual_address_q;
    reg [31:0] dual_wb_value_q;
    reg [3:0]  dual_base_q;
    reg [3:0]  dual_rd_q;
    reg [3:0]  dual_rt2_q;
    reg        dual_is_load_q;
    reg        dual_writeback_q;

    reg [31:0] long_product_q;
    reg [31:0] long_result_low_q;
    reg [31:0] long_result_high_q;
    reg [3:0]  long_rd_lo_q;
    reg [3:0]  long_rd_hi_q;
    reg        long_accumulate_q;

    // Debug monitor event captures. These are registered so a DWT halt
    // request cannot feed back into the data-access condition that created it.
    reg        debug_instruction_retired_q;
    reg [31:0] debug_retire_pc_q;
    reg        fpb_breakpoint_hit_q;
    reg        fpb_event_sent_q;
    reg        dwt_data_access_q;
    reg        dwt_data_write_q;
    reg [31:0] dwt_data_address_q;
    reg [31:0] dwt_data_value_q;
    reg [31:0] dwt_data_pc_q;
    reg [1:0]  dwt_data_size_q;
    reg        dwt_access_pending_q;
    reg        dwt_pending_write_q;
    reg [31:0] dwt_pending_address_q;
    reg [31:0] dwt_pending_value_q;
    reg [31:0] dwt_pending_pc_q;
    reg [1:0]  dwt_pending_size_q;

    // ---------------------------------------------------------------------
    // Fetch/decode operand selection.
    // ---------------------------------------------------------------------
    wire scalar_shift_operation =
        (dec_op_group == `M3_OP_LSL) || (dec_op_group == `M3_OP_LSR) ||
        (dec_op_group == `M3_OP_ASR) || (dec_op_group == `M3_OP_ROR);
    wire is_it_instruction =
        (dec_system_operation == M3_SYS_NOP) && (dec_it_mask != 4'b0000);
    wire is_register_branch =
        (dec_branch_kind == M3_BR_REGISTER);
    wire is_load_or_store =
        dec_is_load || dec_is_store || dec_is_dual;
    wire is_div_instruction = (dec_op_group == `M3_OP_DIV);
    wire is_mul_instruction = (dec_op_group == `M3_OP_MUL);
    wire is_multi_instruction = dec_is_multiple;
    assign pc_as_gpr = instruction_pc + 32'd4;

    // The third read port supplies the accumulator or a multiple-transfer
    // source register. Scalar shifts use Rm as the count register and Rdn as
    // the value, so no special redirect of read port A is required.
    assign rf_read_a =
        (debug_halted_q && debug_reg_access_valid &&
         !debug_reg_access_write)
        ? debug_reg_selector[3:0]
        : (core_state_q == CORE_EXC_STACK_START ||
           core_state_q == CORE_EXC_STACK_WAIT)
        ? exception_frame_register(exception_frame_index_q)
        : dec_rn;
    assign rf_read_b = dec_rm;
    assign rf_read_c = (core_state_q == CORE_MULTI_SCAN ||
                        core_state_q == CORE_MULTI_WAIT)
                     ? multi_index_q[3:0]
                     : (core_state_q == CORE_DUAL_FIRST)
                       ? dual_rd_q
                     : (core_state_q == CORE_DUAL_SECOND)
                       ? dual_rt2_q
                     : (dec_is_exclusive && dec_is_store)
                       ? dec_rt2
                       : (is_mul_instruction && dec_result_is_64bit &&
                          dec_multiply_accumulate)
                         ? dec_rd
                         : is_load_or_store ? dec_rd : dec_ra;
    assign rf_read_d = dec_rt2;

    wire [31:0] address_base_raw =
        (dec_literal_base || (dec_rn == 4'hF))
        ? {pc_as_gpr[31:2], 2'b00}
        : rf_data_a;
    wire [31:0] register_offset_value;
    // Some indexed encodings put a signed displacement in imm32 and clear
    // add_offset, while simple forms keep a positive magnitude. Normalize to
    // a magnitude plus direction before entering the address generator.
    wire [31:0] memory_immediate_magnitude =
        dec_imm32[31] ? (~dec_imm32 + 32'd1) : dec_imm32;
    wire [31:0] memory_offset =
        dec_offset_is_register ? register_offset_value
                               : memory_immediate_magnitude;
    wire memory_add_offset =
        dec_offset_is_register ? 1'b1
                               : (dec_add_offset && !dec_imm32[31]);

    wire [31:0] memory_effective_address_comb;
    wire [31:0] memory_writeback_value_comb;

    m3_address_unit memory_address_unit (
        .base(address_base_raw),
        .offset(memory_offset),
        .add_offset(memory_add_offset),
        .pre_index(dec_pre_index),
        .writeback(dec_writeback),
        .access_size(dec_mem_size),
        .effective_address(memory_effective_address_comb),
        .base_writeback(memory_writeback_value_comb),
        .alignment_fault(),
        .byte_lane_offset()
    );

    // Private Peripheral Bus accesses are handled internally. The SCS owns
    // 0xE000E000-0xE000EFFF; DWT and FPB occupy the two following 4 KiB pages.
    wire is_scs_address =
        (memory_effective_address_comb[31:12] == 20'hE000E);
    wire is_system_debug_address =
        (memory_effective_address_comb[31:12] == 20'hE0001) ||
        (memory_effective_address_comb[31:12] == 20'hE0002);
    wire debug_ppb_is_scs =
        (debug_ppb_paddr[31:12] == 20'hE000E);
    wire debug_ppb_is_system_debug =
        (debug_ppb_paddr[31:12] == 20'hE0001) ||
        (debug_ppb_paddr[31:12] == 20'hE0002);
    wire debug_ppb_mapped =
        debug_ppb_is_scs || debug_ppb_is_system_debug;
    wire debug_ppb_active = debug_ppb_psel && debug_ppb_penable;
    wire debug_ppb_accept =
        debug_ppb_active && debug_ppb_mapped && !scalar_ppb_access;
    wire is_ppb_address = is_scs_address || is_system_debug_address;
    wire scalar_ppb_access =
        (core_state_q == CORE_READY) && instruction_valid &&
        (dec_is_load || dec_is_store) &&
        !dec_is_multiple && !dec_is_dual && is_ppb_address &&
        !exception_select_valid && !exception_return_request &&
        !debug_blocks_execution;
    wire [31:0] scalar_ppb_aligned_address = {
        memory_effective_address_comb[31:2], 2'b00
    };
    assign scs_offset =
        (debug_ppb_accept && debug_ppb_is_scs)
        ? debug_ppb_paddr[11:0]
        : scalar_ppb_aligned_address[11:0];
    assign scs_write_enable =
        (scalar_ppb_access && is_scs_address && dec_is_store &&
         condition_passed && mpu_privileged) ||
        (debug_ppb_accept && debug_ppb_is_scs &&
         debug_ppb_pwrite);
    wire [31:0] scalar_ppb_write_data =
        (dec_mem_size == `M3_SIZE_BYTE)
        ? (rf_data_c << (memory_effective_address_comb[1:0] * 8))
        : (dec_mem_size == `M3_SIZE_HALF)
          ? (rf_data_c << (memory_effective_address_comb[1] * 16))
          : rf_data_c;
    assign scs_write_data =
        (debug_ppb_accept && debug_ppb_is_scs)
        ? debug_ppb_pwdata : scalar_ppb_write_data;
    assign scs_write_strobes =
        (debug_ppb_accept && debug_ppb_is_scs)
        ? debug_ppb_pstrb :
          (dec_mem_size == `M3_SIZE_BYTE)
          ? (4'b0001 << memory_effective_address_comb[1:0])
          : (dec_mem_size == `M3_SIZE_HALF)
            ? (memory_effective_address_comb[1] ? 4'b1100 : 4'b0011)
            : 4'b1111;
    wire scalar_system_debug_access =
        scalar_ppb_access && is_system_debug_address;
    wire system_debug_write_enable =
        (scalar_system_debug_access && dec_is_store &&
         condition_passed && mpu_privileged) ||
        (debug_ppb_accept && debug_ppb_is_system_debug &&
         debug_ppb_pwrite);
    wire system_debug_read_enable =
        (scalar_system_debug_access && dec_is_load &&
         condition_passed) ||
        (debug_ppb_accept && debug_ppb_is_system_debug &&
         !debug_ppb_pwrite);

    wire [11:0] mpu_scs_offset = scs_offset - 12'hD90;
    wire is_mpu_register_access =
        (scs_offset >= 12'hD90) && (scs_offset <= 12'hDB8) &&
        (scs_offset[1:0] == 2'b00);
    wire [31:0] mpu_read_data;
    wire [31:0] scs_read_data_extended =
        is_mpu_register_access ? mpu_read_data : scs_read_data;
    wire [31:0] ppb_read_data =
        is_system_debug_address ? system_debug_read_data :
                                  scs_read_data_extended;

    assign debug_ppb_pready =
        debug_ppb_active &&
        (!debug_ppb_mapped || !scalar_ppb_access);
    assign debug_ppb_prdata =
        debug_ppb_is_system_debug ? system_debug_read_data :
                                    scs_read_data_extended;
    assign debug_ppb_pslverr =
        debug_ppb_active && !debug_ppb_mapped;
    wire mpu_instruction_fault;
    wire mpu_data_fault;
    wire mpu_instruction_cacheable;
    wire mpu_data_cacheable;
    wire mpu_data_bufferable;
    wire mpu_data_shareable;
    wire [2:0] mpu_data_tex;
    wire mpu_privileged =
        (current_exception != 9'b0) || !control_q[0];
    wire mpu_high_priority_handler =
        (current_exception == 9'd2) ||
        (current_exception == 9'd3);
    wire mpu_check_instruction =
        (boot_phase_q == BOOT_RUN) && fetch_instr_req &&
        !debug_blocks_execution;
    wire [31:0] mpu_scalar_data_address =
        dec_branch_kind == M3_BR_TABLE
        ? rf_data_a + (rf_data_b << dec_branch_table_halfword)
        : memory_effective_address_comb;
    wire [31:0] mpu_multi_start_address =
        (dec_address_mode == M3_ADDR_DECREMENT_BEFORE)
        ? rf_data_a - (count_register_list(dec_reglist) * 4)
        : rf_data_a;
    wire [31:0] mpu_data_access_address =
        (core_state_q == CORE_MULTI_SCAN ||
         core_state_q == CORE_MULTI_WAIT)
        ? multi_address_q :
        (core_state_q == CORE_DUAL_FIRST)
        ? dual_address_q :
        (core_state_q == CORE_DUAL_SECOND)
        ? dual_address_q + 32'd4 :
        ((core_state_q == CORE_READY) && is_multi_instruction)
        ? mpu_multi_start_address :
        mpu_scalar_data_address;
    wire mpu_data_write =
        (core_state_q == CORE_MULTI_SCAN ||
         core_state_q == CORE_MULTI_WAIT)
        ? !multi_is_load_q :
        (core_state_q == CORE_DUAL_FIRST ||
         core_state_q == CORE_DUAL_SECOND)
        ? !dual_is_load_q :
        dec_is_store;
    wire mpu_check_data =
        ((core_state_q == CORE_READY) && instruction_valid &&
         (is_load_or_store || is_multi_instruction) &&
         condition_passed &&
         !is_ppb_address && !debug_blocks_execution) ||
        ((core_state_q == CORE_MULTI_SCAN) &&
         multi_reglist_q[multi_index_q] &&
         !bus_busy && !bus_done) ||
        ((core_state_q == CORE_DUAL_FIRST) &&
         !bus_busy && !bus_done) ||
        ((core_state_q == CORE_DUAL_SECOND) &&
         !bus_busy && !bus_done);
    wire ppb_unprivileged_write_fault =
        scalar_ppb_access && dec_is_store && condition_passed &&
        !mpu_privileged;

    function [31:0] default_memory_attributes;
        input [31:0] address;
        begin
            case (address[31:29])
                3'b000: default_memory_attributes = 32'h0002_0000;
                3'b001: default_memory_attributes = 32'h0003_0000;
                3'b010: default_memory_attributes = 32'h1000_0000;
                3'b011: default_memory_attributes = 32'h0003_0000;
                3'b100: default_memory_attributes = 32'h0002_0000;
                3'b101: default_memory_attributes = 32'h1004_0000;
                3'b110: default_memory_attributes = 32'h1000_0000;
                default: default_memory_attributes = 32'h1004_0000;
            endcase
        end
    endfunction

    generate
        if (ENABLE_MPU) begin : g_mpu
            m3_mpu memory_protection_unit (
                .clk(clk),
                .reset_n(execution_reset_n),
                .write_enable(scs_write_enable && is_mpu_register_access),
                .register_offset(mpu_scs_offset[5:0]),
                .write_data(scs_write_data),
                .write_strobes(scs_write_strobes),
                .read_data(mpu_read_data),
                .privileged(mpu_privileged),
                .high_priority_handler(mpu_high_priority_handler),
                .instruction_access(mpu_check_instruction),
                .instruction_address(fetch_instr_addr),
                .instruction_allowed(),
                .instruction_fault(mpu_instruction_fault),
                .instruction_cacheable(mpu_instruction_cacheable),
                .data_access(mpu_check_data),
                .data_write(mpu_data_write),
                .data_address(mpu_data_access_address),
                .data_allowed(),
                .data_fault(mpu_data_fault),
                .data_cacheable(mpu_data_cacheable),
                .data_bufferable(mpu_data_bufferable),
                .data_shareable(mpu_data_shareable),
                .data_tex(mpu_data_tex)
            );
        end else begin : g_no_mpu
            wire [31:0] instruction_default_attributes =
                default_memory_attributes(fetch_instr_addr);
            wire [31:0] data_default_attributes =
                default_memory_attributes(mpu_data_access_address);

            assign mpu_read_data = 32'b0;
            assign mpu_instruction_fault = 1'b0;
            assign mpu_data_fault = 1'b0;
            assign mpu_instruction_cacheable =
                instruction_default_attributes[17];
            assign mpu_data_cacheable = data_default_attributes[17];
            assign mpu_data_bufferable = data_default_attributes[16];
            assign mpu_data_shareable = data_default_attributes[18];
            assign mpu_data_tex = 3'b0;
        end
    endgenerate

    assign instr_cacheable = mpu_instruction_cacheable;
    assign data_cacheable = mpu_data_cacheable;
    assign data_bufferable = mpu_data_bufferable;
    assign data_shareable = mpu_data_shareable;
    assign icache_enable = scs_ccr[17];
    assign dcache_enable = scs_ccr[16];

    function [3:0] exception_frame_register;
        input [3:0] frame_index;
        begin
            case (frame_index)
                4'd0: exception_frame_register = 4'd0;
                4'd1: exception_frame_register = 4'd1;
                4'd2: exception_frame_register = 4'd2;
                4'd3: exception_frame_register = 4'd3;
                4'd4: exception_frame_register = 4'd12;
                4'd5: exception_frame_register = 4'd14;
                default: exception_frame_register = 4'd0;
            endcase
        end
    endfunction

    wire [31:0] exception_stack_write_data =
        (exception_frame_index_q == 4'd6) ? exception_return_pc_q :
        (exception_frame_index_q == 4'd7) ? exception_saved_xpsr_q :
                                             rf_data_a;
    wire [31:0] exception_stack_address =
        exception_frame_pointer_q + {26'b0, exception_frame_index_q, 2'b00};

    wire it_instruction_condition_passed =
        condition_is_true(it_current_condition,
                          flag_n, flag_z, flag_c, flag_v);

    wire condition_passed =
        (dec_branch_kind == M3_BR_CONDITIONAL)
        ? condition_is_true(dec_condition, flag_n, flag_z, flag_c, flag_v)
        : (dec_branch_kind == M3_BR_CBZ)
          ? (rf_data_a == 32'b0)
          : (dec_branch_kind == M3_BR_CBNZ)
            ? (rf_data_a != 32'b0)
            : in_it_block ? it_instruction_condition_passed : 1'b1;

    wire [31:0] next_instruction_pc =
        instruction_pc + (instruction_is_32bit ? 32'd4 : 32'd2);
    wire [31:0] direct_branch_target = pc_as_gpr + dec_imm32;
    wire [31:0] register_branch_target = rf_data_b;
    wire [31:0] branch_target = is_register_branch
                              ? register_branch_target
                              : direct_branch_target;
    wire branch_redirect =
        (core_state_q == CORE_READY) && instruction_valid &&
        (dec_branch_kind != M3_BR_NONE) && condition_passed &&
        (dec_branch_kind != M3_BR_TABLE) &&
        !exception_select_valid && !debug_blocks_execution;
    wire exception_return_request =
        (core_state_q == CORE_READY) && instruction_valid &&
        (current_exception != 9'b0) &&
        (dec_branch_kind == M3_BR_REGISTER) && branch_redirect &&
        (branch_target[31:28] == 4'hF) &&
        !debug_blocks_execution;
    wire exception_return_valid =
        (branch_target[31:4] == 28'hFFFF_FFF) &&
        ((branch_target[3:0] == 4'h1) ||
         (branch_target[3:0] == 4'h9) ||
         (branch_target[3:0] == 4'hD));

    // ---------------------------------------------------------------------
    // Scalar ALU input mapping.
    // ---------------------------------------------------------------------
    reg [31:0] alu_a_comb;
    reg [31:0] alu_b_comb;
    reg [4:0]  alu_op_comb;
    reg [5:0]  alu_shift_comb;
    reg [1:0]  alu_shift_type_comb;
    reg        alu_shift_enable_comb;
    reg        alu_shift_rrx_comb;
    reg        alu_invert_a_comb;
    reg        alu_invert_b_comb;

    assign alu_operand_a = alu_a_comb;
    assign alu_operand_b = alu_b_comb;
    assign alu_operation = alu_op_comb;
    assign alu_shift_amount = alu_shift_comb;
    assign alu_shift_type = alu_shift_type_comb;
    assign alu_shift_enable = alu_shift_enable_comb;
    assign alu_shift_rrx = alu_shift_rrx_comb;
    assign alu_invert_a = alu_invert_a_comb;
    assign alu_invert_b = alu_invert_b_comb;
    assign register_offset_value = alu_shifted_value;

    always @* begin
        alu_a_comb = rf_data_a;
        alu_b_comb = (is_load_or_store && dec_offset_is_register)
                   ? rf_data_b
                   : dec_imm_valid ? dec_imm32 : rf_data_b;
        alu_op_comb = M3_ALU_PASS;
        alu_shift_comb = dec_shift_by_reg ? rf_data_b[5:0]
                                          : dec_shift_amount;
        alu_shift_type_comb = dec_shift_type;
        alu_shift_enable_comb = (dec_shift_amount != 6'd0) ||
                                dec_shift_by_reg ||
                                (dec_sub_op == M3_SUB_RRX);
        alu_shift_rrx_comb = (dec_sub_op == M3_SUB_RRX);
        alu_invert_a_comb = dec_invert_a;
        alu_invert_b_comb = dec_invert_b;

        case (dec_op_group)
            `M3_OP_ADD:  alu_op_comb = (dec_sub_op == M3_SUB_CMN)
                                      ? M3_ALU_CMN : M3_ALU_ADD;
            `M3_OP_SUB:  alu_op_comb = M3_ALU_SUB;
            `M3_OP_ADC:  alu_op_comb = M3_ALU_ADC;
            `M3_OP_SBC:  alu_op_comb = M3_ALU_SBC;
            `M3_OP_RSB:  alu_op_comb = M3_ALU_RSB;
            `M3_OP_AND:  alu_op_comb = M3_ALU_AND;
            `M3_OP_ORR:  alu_op_comb = M3_ALU_ORR;
            `M3_OP_EOR:  alu_op_comb = M3_ALU_EOR;
            `M3_OP_MOV:  alu_op_comb = (dec_sub_op == M3_SUB_MVN)
                                      ? M3_ALU_MVN : M3_ALU_MOV;
            `M3_OP_CMP:  alu_op_comb = M3_ALU_CMP;
            `M3_OP_TST:  alu_op_comb = M3_ALU_TST;
            `M3_OP_LSL: begin
                alu_op_comb = M3_ALU_PASS;
                alu_a_comb = 32'b0;
                alu_b_comb = dec_shift_by_reg ? rf_data_a : rf_data_b;
                alu_shift_type_comb = 2'd0;
                if (dec_shift_by_reg && rf_data_b[7:6] != 2'b00)
                    alu_shift_comb = 6'd63;
                else if (dec_shift_by_reg)
                    alu_shift_comb = rf_data_b[5:0];
            end
            `M3_OP_LSR: begin
                alu_op_comb = M3_ALU_PASS;
                alu_a_comb = 32'b0;
                alu_b_comb = dec_shift_by_reg ? rf_data_a : rf_data_b;
                alu_shift_type_comb = 2'd1;
                if (dec_shift_by_reg && rf_data_b[7:6] != 2'b00)
                    alu_shift_comb = 6'd63;
                else if (dec_shift_by_reg)
                    alu_shift_comb = rf_data_b[5:0];
            end
            `M3_OP_ASR: begin
                alu_op_comb = M3_ALU_PASS;
                alu_a_comb = 32'b0;
                alu_b_comb = dec_shift_by_reg ? rf_data_a : rf_data_b;
                alu_shift_type_comb = 2'd2;
                if (dec_shift_by_reg && rf_data_b[7:6] != 2'b00)
                    alu_shift_comb = 6'd63;
                else if (dec_shift_by_reg)
                    alu_shift_comb = rf_data_b[5:0];
            end
            `M3_OP_ROR: begin
                alu_op_comb = M3_ALU_PASS;
                alu_a_comb = 32'b0;
                alu_b_comb = dec_shift_by_reg ? rf_data_a : rf_data_b;
                alu_shift_type_comb = 2'd3;
                if (dec_shift_by_reg) begin
                    alu_shift_comb = rf_data_b[4:0];
                    if (alu_shift_comb == 6'd0)
                        alu_shift_comb = 6'd32;
                end
            end
            default: alu_op_comb = M3_ALU_PASS;
        endcase

        if (dec_sub_op == M3_SUB_MVN)
            alu_invert_a_comb = 1'b0;

        // ADR and ADD Rd,PC use PC+4 with bits[1:0] forced to zero. Keep the
        // unaligned PC only for byte-addressed PC-relative memory literals,
        // which are aligned separately by address_base_raw.
        if (!scalar_shift_operation && (dec_rn == 4'hF))
            alu_a_comb = {pc_as_gpr[31:2], 2'b00};
        if (!scalar_shift_operation && (dec_rm == 4'hF))
            alu_b_comb = {pc_as_gpr[31:2], 2'b00};
    end

    // ---------------------------------------------------------------------
    // Sub-operation results not covered by the scalar ALU.
    // ---------------------------------------------------------------------
    reg [31:0] execute_result_base_comb;
    wire [31:0] execute_result_comb;
    integer bit_index;

    always @* begin
        execute_result_base_comb = alu_result;
        case (dec_sub_op)
            M3_SUB_SXTB: execute_result_base_comb = {{24{rf_data_b[7]}},
                                              rf_data_b[7:0]};
            M3_SUB_SXTH: execute_result_base_comb = {{16{rf_data_b[15]}},
                                              rf_data_b[15:0]};
            M3_SUB_UXTB: execute_result_base_comb = {24'b0, rf_data_b[7:0]};
            M3_SUB_UXTH: execute_result_base_comb = {16'b0, rf_data_b[15:0]};
            M3_SUB_REV:  execute_result_base_comb = reverse_bytes(rf_data_b);
            M3_SUB_REV16: execute_result_base_comb =
                {rf_data_b[23:16], rf_data_b[31:24],
                 rf_data_b[7:0], rf_data_b[15:8]};
            M3_SUB_REVSH: execute_result_base_comb =
                {{16{rf_data_b[7]}}, rf_data_b[7:0]};
            M3_SUB_RBIT: execute_result_base_comb = reverse_bits(rf_data_b);
            M3_SUB_CLZ:  execute_result_base_comb =
                {26'b0, count_leading_zeros(rf_data_b)};
            M3_SUB_MOVW: execute_result_base_comb =
                {16'b0, dec_imm32[15:0]};
            M3_SUB_MOVT: execute_result_base_comb =
                {dec_imm32[15:0], rf_data_a[15:0]};
            M3_SUB_BFC: begin
                execute_result_base_comb = rf_data_a;
                for (bit_index = 0; bit_index < 32;
                     bit_index = bit_index + 1)
                    if ((bit_index >= dec_bitfield_lsb) &&
                        (bit_index < (dec_bitfield_lsb +
                                      dec_bitfield_width)))
                        execute_result_base_comb[bit_index] = 1'b0;
            end
            M3_SUB_BFI: begin
                execute_result_base_comb = rf_data_a;
                for (bit_index = 0; bit_index < 32;
                     bit_index = bit_index + 1)
                    if ((bit_index >= dec_bitfield_lsb) &&
                        (bit_index < (dec_bitfield_lsb +
                                      dec_bitfield_width)))
                        execute_result_base_comb[bit_index] =
                            rf_data_b[bit_index - dec_bitfield_lsb];
            end
            M3_SUB_SBFX: begin
                for (bit_index = 0; bit_index < 32;
                     bit_index = bit_index + 1) begin
                    if (bit_index < dec_bitfield_width)
                        execute_result_base_comb[bit_index] =
                            rf_data_b[dec_bitfield_lsb + bit_index];
                    else
                        execute_result_base_comb[bit_index] =
                            rf_data_b[dec_bitfield_lsb +
                                      dec_bitfield_width - 1'b1];
                end
            end
            M3_SUB_UBFX: begin
                execute_result_base_comb = 32'b0;
                for (bit_index = 0; bit_index < 32;
                     bit_index = bit_index + 1)
                    if (bit_index < dec_bitfield_width)
                        execute_result_base_comb[bit_index] =
                            rf_data_b[dec_bitfield_lsb + bit_index];
            end
            M3_SUB_SSAT, M3_SUB_USAT: begin
                if (dec_saturate_unsigned) begin
                    if (rf_data_b > ((32'd1 << dec_bitfield_width) - 1))
                        execute_result_base_comb =
                            (32'd1 << dec_bitfield_width) - 1;
                    else
                        execute_result_base_comb = rf_data_b;
                end else begin
                    if ($signed(rf_data_b) >
                        $signed((32'd1 << (dec_bitfield_width - 1'b1)) - 1))
                        execute_result_base_comb =
                            (32'd1 << (dec_bitfield_width - 1'b1)) - 1;
                    else if ($signed(rf_data_b) <
                             -$signed(32'd1 << (dec_bitfield_width - 1'b1)))
                        execute_result_base_comb =
                            -$signed(32'd1 << (dec_bitfield_width - 1'b1));
                    else
                        execute_result_base_comb = rf_data_b;
                end
            end
            default: begin
                execute_result_base_comb = alu_result;
            end
        endcase
    end

    // ---------------------------------------------------------------------
    // Register write selection. One write port is sufficient because cases
    // that update two registers use explicit completion states.
    // ---------------------------------------------------------------------
    reg        rf_write_enable_comb;
    reg [3:0]  rf_write_addr_comb;
    reg [31:0] rf_write_data_comb;

    assign rf_write_enable = rf_write_enable_comb;
    assign rf_write_addr = rf_write_addr_comb;
    assign rf_write_data = rf_write_data_comb;

    wire scalar_register_write =
        (core_state_q == CORE_READY) &&
        instruction_valid && condition_passed &&
        !exception_select_valid && !exception_return_request &&
        !debug_blocks_execution &&
        dec_reg_write && !is_load_or_store &&
        !is_multi_instruction && !is_div_instruction &&
        !(is_mul_instruction && dec_result_is_64bit) &&
        (dec_rd != 4'hF);

    reg [31:0] loaded_value_comb;
    wire mem_access_crosses_word =
        ((ex_mem_size_q == `M3_SIZE_HALF) &&
         (mem_address_q[1:0] == 2'b11)) ||
        ((ex_mem_size_q == `M3_SIZE_WORD) &&
         (mem_address_q[1:0] != 2'b00));
    always @* begin
        // Cross-word accesses are assembled by the bus controller and are
        // returned already aligned to the requested byte sequence.
        loaded_value_comb = mem_access_crosses_word
                          ? bus_read_data
                          : (bus_read_data >>
                             (mem_address_q[1:0] * 8));
        case (ex_mem_size_q)
            2'd0: begin
                loaded_value_comb = mem_is_load_q && ex_mem_signed_q
                                  ? {{24{loaded_value_comb[7]}},
                                     loaded_value_comb[7:0]}
                                  : {24'b0, loaded_value_comb[7:0]};
            end
            2'd1: begin
                if (ex_mem_signed_q)
                    loaded_value_comb = {{16{loaded_value_comb[15]}},
                                         loaded_value_comb[15:0]};
                else
                    loaded_value_comb = {16'b0,
                                         loaded_value_comb[15:0]};
            end
            default: ;
        endcase
    end

    wire load_exception_return_candidate =
        (core_state_q == CORE_MEMORY) && bus_done &&
        mem_is_load_q && (ex_rd_q == 4'hF) &&
        (current_exception != 9'b0) &&
        (loaded_value_comb[31:28] == 4'hF);
    wire load_exception_return_valid =
        (loaded_value_comb[31:4] == 28'hFFFF_FFF) &&
        ((loaded_value_comb[3:0] == 4'h1) ||
         (loaded_value_comb[3:0] == 4'h9) ||
         (loaded_value_comb[3:0] == 4'hD));

    always @* begin
        rf_write_enable_comb = 1'b0;
        rf_write_addr_comb = dec_rd;
        rf_write_data_comb = execute_result_comb;

        if (debug_register_write &&
            ((debug_reg_selector <= 7'h0C) ||
             (debug_reg_selector == 7'h0D) ||
             (debug_reg_selector == 7'h0E) ||
             (debug_reg_selector == 7'h11) ||
             (debug_reg_selector == 7'h12))) begin
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb =
                (debug_reg_selector == 7'h0E) ? 4'd14 : 4'd13;
            if (debug_reg_selector <= 7'h0C)
                rf_write_addr_comb = debug_reg_selector[3:0];
            rf_write_data_comb = debug_reg_write_data;
        end else if ((core_state_q == CORE_READY) && exception_select_valid &&
            (boot_phase_q == BOOT_RUN)) begin
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = 4'd13;
            rf_write_data_comb = (active_sp - 32'd32) & 32'hFFFF_FFF8;
        end else if (exception_unstack_complete) begin
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = 4'd13;
            rf_write_data_comb =
                exception_frame_pointer_q + 32'd32 +
                (bus_read_data[9] ? 32'd4 : 32'd0);
        end else if ((core_state_q == CORE_EXC_UNSTACK_START) &&
                     bus_done && (exception_frame_index_q <= 4'd5)) begin
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb =
                exception_frame_register(exception_frame_index_q);
            rf_write_data_comb = bus_read_data;
        end else if (boot_phase_q == BOOT_SP && bus_done) begin
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = 4'd13;
            rf_write_data_comb = bus_read_data;
        end else if (exception_vector_complete) begin
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = 4'd14;
            rf_write_data_comb = exception_return_value_q;
        end else if ((core_state_q == CORE_READY) && instruction_valid &&
                     condition_passed && branch_redirect &&
                     dec_branch_link) begin
            // BL/BLX writes a Thumb return address to LR.
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = 4'd14;
            rf_write_data_comb = {next_instruction_pc[31:1], 1'b1};
        end else if ((core_state_q == CORE_READY) && instruction_valid &&
                     condition_passed && dec_is_exclusive && dec_is_store &&
                     !exclusive_monitor_match) begin
            // A failed STREX reports failure in Rd without touching memory.
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = dec_rd;
            rf_write_data_comb = 32'd1;
        end else if ((core_state_q == CORE_READY) && instruction_valid &&
                     condition_passed && scalar_ppb_access &&
                     dec_is_load && !dec_is_multiple && !dec_is_dual) begin
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = dec_rd;
            rf_write_data_comb = ppb_read_data;
        end else if (scalar_register_write) begin
            rf_write_enable_comb = 1'b1;
            rf_write_data_comb =
                (dec_op_group == `M3_OP_MUL &&
                 !(dec_sub_op == M3_SUB_SMULL || dec_sub_op == M3_SUB_UMULL ||
                   dec_sub_op == M3_SUB_SMLAL || dec_sub_op == M3_SUB_UMLAL))
                ? multiplier_result_low : execute_result_comb;
        end else if (core_state_q == CORE_MEMORY && bus_done &&
                     mem_is_load_q && !mem_branch_table_q) begin
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = ex_rd_q;
            rf_write_data_comb = loaded_value_comb;
        end else if (core_state_q == CORE_MEMORY && bus_done &&
                     ex_is_exclusive_q && !mem_is_load_q) begin
            // STREX reports success in Rd after the conditional store
            // completes. The store data came from Rt2, not this status word.
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = ex_rd_q;
            rf_write_data_comb = 32'd0;
        end else if (core_state_q == CORE_MEMORY && bus_done &&
                     !mem_is_load_q && ex_writeback_q) begin
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = ex_rn_q;
            rf_write_data_comb = mem_wb_value_q;
        end else if (core_state_q == CORE_MEMORY_WB) begin
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = ex_rn_q;
            rf_write_data_comb = mem_wb_value_q;
        end else if (core_state_q == CORE_MULTI_WAIT && bus_done &&
                     multi_is_load_q && (multi_index_q < 5'd15)) begin
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = multi_index_q[3:0];
            rf_write_data_comb = bus_read_data;
        end else if (core_state_q == CORE_MULTI_WB &&
                     multi_writeback_q) begin
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = multi_base_q;
            rf_write_data_comb =
                (multi_address_mode_q == M3_ADDR_DECREMENT_BEFORE)
                ? multi_start_address_q
                : multi_start_address_q + (multi_count_q * 4);
        end else if (core_state_q == CORE_DUAL_FIRST && bus_done &&
                     dual_is_load_q) begin
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = dual_rd_q;
            rf_write_data_comb = bus_read_data;
        end else if (core_state_q == CORE_DUAL_SECOND && bus_done &&
                     dual_is_load_q) begin
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = dual_rt2_q;
            rf_write_data_comb = bus_read_data;
        end else if (core_state_q == CORE_DUAL_WB &&
                     dual_writeback_q) begin
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = dual_base_q;
            rf_write_data_comb = dual_wb_value_q;
        end else if (core_state_q == CORE_DIVIDE && div_done) begin
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = ex_rd_q;
            rf_write_data_comb = div_quotient;
        end else if (core_state_q == CORE_LONG_LOW) begin
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = long_rd_lo_q;
            rf_write_data_comb = long_result_low_q;
        end else if (core_state_q == CORE_LONG_HIGH) begin
            rf_write_enable_comb = 1'b1;
            rf_write_addr_comb = long_rd_hi_q;
            rf_write_data_comb = long_result_high_q;
        end
    end

    // ---------------------------------------------------------------------
    // System register read/write mapping.
    // ---------------------------------------------------------------------
    reg [31:0] special_register_read_comb;
    always @* begin
        case (dec_special_register)
            8'd0: special_register_read_comb = xpsr_value;
            8'd1: special_register_read_comb = xpsr_value & 32'hF800_0000;
            8'd2: special_register_read_comb =
                xpsr_value & 32'hF700_0000;
            8'd3: special_register_read_comb = xpsr_value;
            8'd5: special_register_read_comb = {23'b0, current_exception};
            8'd6: special_register_read_comb =
                xpsr_value & 32'h0700_FC00;
            8'd7: special_register_read_comb =
                xpsr_value & 32'h0700_FC00;
            8'd8: special_register_read_comb = active_sp;
            8'd9: special_register_read_comb = active_sp;
            8'd16: special_register_read_comb = primask_q;
            8'd17, 8'd18: special_register_read_comb = basepri_q;
            8'd19: special_register_read_comb = faultmask_q;
            8'd20: special_register_read_comb = {24'b0, control_q};
            default: special_register_read_comb = 32'b0;
        endcase
    end

    assign execute_result_comb =
        (dec_system_operation == M3_SYS_MRS)
        ? special_register_read_comb : execute_result_base_comb;

    wire [31:0] msr_source_value = rf_data_a;
    wire msr_privileged =
        (current_exception != 9'b0) || !control_q[0];
    assign psr_msr_apsr_write =
        (core_state_q == CORE_READY) && instruction_valid &&
        !exception_select_valid && !exception_return_request &&
        condition_passed && (dec_system_operation == M3_SYS_MSR) &&
        msr_privileged &&
        ((dec_special_register == 8'd0) ||
         (dec_special_register == 8'd1) ||
         (dec_special_register == 8'd2) ||
         (dec_special_register == 8'd3));
    assign psr_msr_apsr_value = msr_source_value;

    wire it_instruction_executes =
        (core_state_q == CORE_READY) && instruction_valid &&
        is_it_instruction && !debug_blocks_execution;
    assign psr_it_write =
        it_instruction_executes ||
        ((core_state_q == CORE_READY) && instruction_valid &&
         instruction_accept && in_it_block && !is_it_instruction);
    assign psr_it_value = it_instruction_executes
                        ? {dec_it_first_condition, dec_it_mask}
                        : next_it_state;
    assign psr_it_clear = 1'b0;

    assign psr_alu_flags_write =
        (core_state_q == CORE_READY) && instruction_valid &&
        !exception_select_valid && !exception_return_request &&
        !debug_blocks_execution &&
        condition_passed && dec_setflags &&
        !(is_load_or_store || is_multi_instruction);

    wire exception_vector_complete =
        (core_state_q == CORE_EXC_VECTOR) && bus_done && !bus_error;
    wire exception_unstack_complete =
        (core_state_q == CORE_EXC_UNSTACK_START) && bus_done &&
        !bus_error && (exception_frame_index_q == 4'd7);
    assign psr_exception_entry = exception_vector_complete;
    assign psr_exception_number = exception_number_q;
    assign psr_exception_return =
        exception_unstack_complete || debug_write_xpsr;
    assign psr_returned_xpsr = debug_write_xpsr
                             ? debug_reg_write_data
                             : exception_unstack_complete
                               ? bus_read_data
                               : exception_restore_xpsr_q;
    assign psr_thumb_clear = 1'b0;

    assign scs_exception_enter = exception_vector_complete;
    assign scs_exception_enter_number = exception_number_q;
    assign scs_exception_exit = exception_unstack_complete;
    assign scs_exception_exit_number = current_exception;
    assign scs_svcall_set =
        (core_state_q == CORE_READY) && instruction_valid &&
        !exception_select_valid && !exception_return_request &&
        !debug_blocks_execution &&
        condition_passed && (dec_system_operation == M3_SYS_SVC);
    wire mpu_fault_request = mpu_instruction_fault || mpu_data_fault;
    wire memfault_delivery_allowed =
        scs_shcsr[16] &&
        (memfault_priority < memfault_execution_priority);
    wire memfault_escalate =
        mpu_fault_request && !memfault_delivery_allowed;
    assign scs_hardfault_set =
        ((core_state_q == CORE_READY) && instruction_valid &&
         !debug_blocks_execution &&
         condition_passed &&
         (dec_illegal || dec_unpredictable || dec_unsupported ||
          (dec_system_operation == M3_SYS_BKPT) ||
          (dec_system_operation == M3_SYS_UDF))) ||
        ppb_unprivileged_write_fault ||
        ((core_state_q == CORE_MEMORY ||
          core_state_q == CORE_MULTI_WAIT) && bus_error) ||
        (exception_return_request && !exception_return_valid) ||
        (load_exception_return_candidate &&
         !load_exception_return_valid) ||
        memfault_escalate;
    assign scs_cfsr_set = {
        30'b0, mpu_data_fault, mpu_instruction_fault
    };
    assign scs_hfsr_set = {1'b0, scs_hardfault_set, 30'b0};
    assign scs_memfault_set =
        mpu_fault_request && memfault_delivery_allowed;
    assign scs_mmfar_set_value = mpu_data_access_address;
    assign scs_mmfar_set_valid =
        mpu_data_fault && !mpu_instruction_fault && !scs_cfsr[7];
    assign scs_mmfar_valid_clear =
        mpu_instruction_fault && !mpu_data_fault;

    // ---------------------------------------------------------------------
    // Control and data-memory request selection.
    // ---------------------------------------------------------------------
    wire [31:0] multi_bus_address = multi_address_q;
    wire [31:0] scalar_bus_address =
        dec_branch_kind == M3_BR_TABLE
        ? rf_data_a + (rf_data_b << dec_branch_table_halfword)
        : memory_effective_address_comb;

    wire scalar_memory_start =
        (core_state_q == CORE_READY) && instruction_valid &&
        !exception_select_valid && !exception_return_request &&
        !debug_blocks_execution &&
        !mpu_instruction_fault && !mpu_data_fault &&
        condition_passed && is_load_or_store &&
        !dec_is_dual && !dec_is_multiple && !is_ppb_address &&
        !(dec_is_exclusive && dec_is_store && !exclusive_monitor_match);

    wire multi_memory_start =
        (core_state_q == CORE_MULTI_SCAN) &&
        multi_reglist_q[multi_index_q] &&
        !bus_busy && !bus_done && !mpu_data_fault;
    wire dual_first_request =
        (core_state_q == CORE_DUAL_FIRST) &&
        !bus_busy && !bus_done && !mpu_data_fault;
    wire dual_second_request =
        (core_state_q == CORE_DUAL_SECOND) &&
        !bus_busy && !bus_done && !mpu_data_fault;

    wire boot_memory_request =
        (((boot_phase_q == BOOT_SP) || (boot_phase_q == BOOT_PC)) &&
         !bus_busy && !bus_done);
    wire exception_stack_request =
        (core_state_q == CORE_EXC_STACK_START) &&
        !bus_busy && !bus_done;
    wire exception_vector_request =
        (core_state_q == CORE_EXC_VECTOR) &&
        !bus_busy && !bus_done;
    wire exception_unstack_request =
        (core_state_q == CORE_EXC_UNSTACK_START) &&
        !bus_busy && !bus_done;
    assign bus_start = boot_memory_request ||
                       scalar_memory_start || multi_memory_start ||
                       dual_first_request || dual_second_request ||
                       exception_stack_request || exception_vector_request ||
                       exception_unstack_request;
    assign bus_address = (boot_phase_q == BOOT_SP) ? scs_vtor :
                         (boot_phase_q == BOOT_PC) ? (scs_vtor + 32'd4) :
                         (exception_stack_request ||
                          exception_unstack_request)
                                            ? exception_stack_address :
                         dual_first_request ? dual_address_q :
                         dual_second_request ? (dual_address_q + 32'd4) :
                         exception_vector_request
                                            ? (scs_vtor +
                                               (exception_number_q * 4)) :
                         multi_memory_start ? multi_bus_address
                                            : scalar_bus_address;
    assign bus_write_enable = boot_memory_request ? 1'b0 :
                              exception_stack_request ? 1'b1 :
                              exception_vector_request ? 1'b0 :
                              exception_unstack_request ? 1'b0 :
                              (dual_first_request ||
                               dual_second_request) ? !dual_is_load_q :
                              multi_memory_start
                            ? !multi_is_load_q
                            : dec_is_store;
    assign bus_write_data = boot_memory_request ? 32'b0 :
                            exception_stack_request
                          ? exception_stack_write_data :
                            (dual_first_request ||
                             dual_second_request)
                          ? rf_data_c :
                            multi_memory_start
                          ? rf_data_c
                          : rf_data_c;
    assign bus_access_size = boot_memory_request ? 2'd2 :
                             (exception_stack_request ||
                              exception_vector_request ||
                              exception_unstack_request ||
                              dual_first_request ||
                              dual_second_request) ? 2'd2 :
                             multi_memory_start ? 2'd2 : dec_mem_size;

    // Exclusive monitor for the single-core educational implementation.
    reg        exclusive_valid_q;
    reg [31:0] exclusive_address_q;
    wire exclusive_monitor_match =
        exclusive_valid_q && (memory_effective_address_comb ==
                              exclusive_address_q);

    // Branch-table entries are loaded before forming the final branch target.
    wire [31:0] table_branch_target = pc_as_gpr +
        (dec_branch_table_halfword ? (bus_read_data[15:0] << 1)
                                   : (bus_read_data[7:0] << 1));

    assign fetch_redirect_valid =
        (boot_phase_q == BOOT_PC && bus_done && bus_read_data[0]) ||
        debug_write_pc ||
        exception_vector_complete ||
        exception_unstack_complete ||
        ((boot_phase_q == BOOT_RUN) &&
         (((core_state_q == CORE_READY) && branch_redirect &&
           !exception_return_request) ||
          ((core_state_q == CORE_MEMORY) && bus_done &&
           mem_branch_table_q) ||
          ((core_state_q == CORE_MULTI_WB) && multi_pc_load_q) ||
          ((core_state_q == CORE_MEMORY) && bus_done && mem_is_load_q &&
           (ex_rd_q == 4'hF) && !load_exception_return_candidate)));

    assign fetch_redirect_addr =
        (boot_phase_q == BOOT_PC) ? {bus_read_data[31:1], 1'b0} :
        debug_write_pc ? {debug_reg_write_data[31:1], 1'b0} :
        exception_vector_complete ? {bus_read_data[31:1], 1'b0} :
        exception_unstack_complete ? {exception_restore_pc_q[31:1], 1'b0} :
        ((core_state_q == CORE_MEMORY) && mem_branch_table_q)
            ? table_branch_target :
        ((core_state_q == CORE_MEMORY) && mem_is_load_q &&
         (ex_rd_q == 4'hF))
            ? {loaded_value_comb[31:1], 1'b0} :
        ((core_state_q == CORE_MULTI_WB) && multi_pc_load_q)
            ? {multi_pc_value_q[31:1], 1'b0} :
        {branch_target[31:1], 1'b0};

    assign instruction_accept =
        (core_state_q == CORE_READY) && instruction_valid &&
        (boot_phase_q == BOOT_RUN) &&
        !exception_select_valid && !exception_return_request &&
        !ppb_unprivileged_write_fault &&
        debug_instruction_allowed &&
        !mpu_instruction_fault && !mpu_data_fault;

    assign instr_req = fetch_instr_req &&
                       !debug_halted_q && !debug_halt_pending_q &&
                       !debug_step_waiting_q && !mpu_instruction_fault;
    // FPB remapping changes only the physical fetch address. The fetch unit
    // retains the original PC so PC-relative operands and MPU checks continue
    // to use the architectural instruction address.
    assign instr_addr = (fpb_remap_valid && fetch_instr_req)
                      ? fpb_remap_address : fetch_instr_addr;

    assign sleep = sleep_q;
    assign lockup = lockup_q;
    assign fault = fault_q;
    assign program_counter = architectural_pc_q;

    assign div_start =
        (core_state_q == CORE_READY) && instruction_valid &&
        !exception_select_valid && !exception_return_request &&
        !debug_blocks_execution &&
        condition_passed && is_div_instruction;

    wire regular_data_bus_start =
        scalar_memory_start || multi_memory_start ||
        dual_first_request || dual_second_request;

    always @(posedge clk or negedge execution_reset_n) begin
        if (!execution_reset_n) begin
            debug_instruction_retired_q <= 1'b0;
            debug_retire_pc_q           <= 32'b0;
            fpb_breakpoint_hit_q        <= 1'b0;
            fpb_event_sent_q            <= 1'b0;
            dwt_data_access_q           <= 1'b0;
            dwt_data_write_q            <= 1'b0;
            dwt_data_address_q          <= 32'b0;
            dwt_data_value_q            <= 32'b0;
            dwt_data_pc_q               <= 32'b0;
            dwt_data_size_q             <= 2'b0;
            dwt_access_pending_q        <= 1'b0;
            dwt_pending_write_q         <= 1'b0;
            dwt_pending_address_q       <= 32'b0;
            dwt_pending_value_q         <= 32'b0;
            dwt_pending_pc_q            <= 32'b0;
            dwt_pending_size_q          <= 2'b0;
        end else begin
            debug_instruction_retired_q <= 1'b0;
            if (instruction_accept && !exception_select_valid) begin
                debug_instruction_retired_q <= 1'b1;
                debug_retire_pc_q <= instruction_pc;
            end

            if (fetch_redirect_valid) begin
                fpb_breakpoint_hit_q <= 1'b0;
                fpb_event_sent_q     <= 1'b0;
            end else if (fetch_instr_req && fetch_request_first) begin
                fpb_breakpoint_hit_q <= fpb_breakpoint_valid;
                fpb_event_sent_q     <= 1'b0;
            end else if (instruction_valid && fpb_breakpoint_hit_q &&
                         !fpb_event_sent_q) begin
                fpb_event_sent_q <= 1'b1;
            end

            dwt_data_access_q <= 1'b0;
            if (regular_data_bus_start) begin
                dwt_access_pending_q  <= 1'b1;
                dwt_pending_write_q   <= bus_write_enable;
                dwt_pending_address_q <= bus_address;
                dwt_pending_value_q   <= bus_write_data;
                dwt_pending_pc_q      <= (core_state_q == CORE_READY)
                                       ? instruction_pc
                                       : fault_return_pc_q;
                dwt_pending_size_q    <= bus_access_size;
            end

            if (dwt_access_pending_q && (bus_done || bus_error)) begin
                dwt_access_pending_q <= 1'b0;
                if (bus_done) begin
                    dwt_data_access_q  <= 1'b1;
                    dwt_data_write_q   <= dwt_pending_write_q;
                    dwt_data_address_q <= dwt_pending_address_q;
                    dwt_data_value_q   <= dwt_pending_write_q
                                        ? dwt_pending_value_q
                                        : bus_read_data;
                    dwt_data_pc_q      <= dwt_pending_pc_q;
                    dwt_data_size_q    <= dwt_pending_size_q;
                end
            end
        end
    end

    // ---------------------------------------------------------------------
    // Internal DWT/FPB window and compact trace integration.
    // ---------------------------------------------------------------------
    generate
        if (ENABLE_DEBUG) begin : g_system_debug
            m3_system_debug system_debug (
                .clk(clk),
                .reset_n(reset_n),
                .write_enable(system_debug_write_enable),
                .read_enable(system_debug_read_enable),
                .address((debug_ppb_accept && debug_ppb_is_system_debug)
                         ? debug_ppb_paddr : scalar_ppb_aligned_address),
                .write_data((debug_ppb_accept && debug_ppb_is_system_debug)
                            ? debug_ppb_pwdata : scalar_ppb_write_data),
                .write_strobes((debug_ppb_accept && debug_ppb_is_system_debug)
                               ? debug_ppb_pstrb : scs_write_strobes),
                .read_data(system_debug_read_data),
                .core_running(!debug_halted_q && !debug_halt_pending_q),
                .core_halted(debug_halted_q),
                .instruction_retire(debug_instruction_retired_q),
                .instruction_pc(debug_retire_pc_q),
                .data_access(dwt_data_access_q),
                .data_write(dwt_data_write_q),
                .data_address(dwt_data_address_q),
                .data_size(dwt_data_size_q),
                .data_value(dwt_data_value_q),
                .fetch_address(fetch_instr_addr),
                .watchpoint_request(dwt_watchpoint_request),
                .watchpoint_pc(dwt_watchpoint_pc),
                .dwt_event_valid(dwt_event_valid),
                .dwt_event_kind(dwt_event_kind),
                .dwt_event_pc(dwt_event_pc),
                .dwt_event_address(dwt_event_address),
                .dwt_event_data(dwt_event_data),
                .fpb_breakpoint_valid(fpb_breakpoint_valid),
                .fpb_breakpoint_address(fpb_breakpoint_address),
                .fpb_remap_valid(fpb_remap_valid),
                .fpb_remap_address(fpb_remap_address)
            );
        end else begin : g_no_system_debug
            assign system_debug_read_data = 32'b0;
            assign dwt_watchpoint_request = 1'b0;
            assign dwt_watchpoint_pc = 32'b0;
            assign dwt_event_valid = 1'b0;
            assign dwt_event_kind = 3'b0;
            assign dwt_event_pc = 32'b0;
            assign dwt_event_address = 32'b0;
            assign dwt_event_data = 32'b0;
            assign fpb_breakpoint_valid = 1'b0;
            assign fpb_breakpoint_address = 32'b0;
            assign fpb_remap_valid = 1'b0;
            assign fpb_remap_address = 32'b0;
        end
    endgenerate

    wire fpb_breakpoint_present =
        instruction_valid && fpb_breakpoint_hit_q &&
        (boot_phase_q == BOOT_RUN) && !debug_halted_q;
    wire fpb_breakpoint_event =
        fpb_breakpoint_present && !fpb_event_sent_q;
    wire hardfault_catch_request =
        debug_vector_catch_active[10] &&
        exception_select_valid &&
        (exception_select_number == 9'd3);
    wire memmanage_catch_request =
        debug_vector_catch_active[4] &&
        exception_select_valid &&
        (exception_select_number == 9'd4);
    wire reset_catch_request =
        debug_vector_catch_active[0] &&
        (boot_phase_q == BOOT_PC) && bus_done && !bus_error;
    wire vector_catch_event =
        hardfault_catch_request || memmanage_catch_request ||
        reset_catch_request;

    assign debug_event_raw =
        fpb_breakpoint_event || dwt_watchpoint_request ||
        vector_catch_event;
    assign debug_event_halt =
        debug_enable_active && debug_event_raw &&
        !debug_halted_q && !debug_halt_pending_q &&
        !debug_step_active_q && !debug_resume_request &&
        !debug_step_request;

    assign debug_event_valid = debug_event_raw;
    assign debug_event_kind =
        fpb_breakpoint_event ? DEBUG_EVENT_FPB :
        dwt_watchpoint_request ? DEBUG_EVENT_DWT :
        reset_catch_request ? DEBUG_EVENT_RESET :
        memmanage_catch_request ? DEBUG_EVENT_MEMMANAGE :
        hardfault_catch_request ? DEBUG_EVENT_HARDFAULT :
        3'b0;
    assign debug_event_pc =
        fpb_breakpoint_event ? fpb_breakpoint_address :
        dwt_watchpoint_request ? dwt_watchpoint_pc :
        reset_catch_request ? architectural_pc_q :
        exception_select_valid ? fault_return_pc_q :
        instruction_pc;
    assign debug_event_address =
        (dwt_watchpoint_request && dwt_data_access_q)
        ? dwt_data_address_q : 32'b0;
    assign debug_event_data =
        (dwt_watchpoint_request && dwt_data_access_q)
        ? dwt_data_value_q : 32'b0;

    wire trace_exception_event =
        exception_vector_complete || exception_unstack_complete;
    wire [8:0] trace_exception_number =
        exception_vector_complete ? exception_number_q :
                                     current_exception;

    generate
        if (ENABLE_DEBUG && ENABLE_TRACE) begin : g_trace_unit
            m3_trace_unit trace_unit (
                .clk(clk),
                .reset_n(reset_n),
                .enable(debug_trace_enable_active),
                .instruction_retire(debug_instruction_retired_q),
                .instruction_pc(debug_retire_pc_q),
                .exception_event(trace_exception_event),
                .exception_enter(exception_vector_complete),
                .exception_number(trace_exception_number),
                .watchpoint_event(dwt_watchpoint_request),
                .watchpoint_pc(dwt_watchpoint_pc),
                .fpb_event(fpb_breakpoint_event),
                .fpb_pc(fpb_breakpoint_address),
                .dwt_event(dwt_event_valid),
                .dwt_kind(dwt_event_kind),
                .dwt_pc(dwt_event_pc),
                .dwt_address(dwt_event_address),
                .dwt_data(dwt_event_data),
                .trace_valid(trace_valid),
                .trace_ready(trace_ready_active),
                .trace_kind(trace_kind),
                .trace_pc(trace_pc),
                .trace_address(trace_address),
                .trace_data(trace_data),
                .trace_exception(trace_exception),
                .overflow()
            );
        end else begin : g_no_trace_unit
            assign trace_valid = 1'b0;
            assign trace_kind = 3'b0;
            assign trace_pc = 32'b0;
            assign trace_address = 32'b0;
            assign trace_data = 32'b0;
            assign trace_exception = 9'b0;
        end
    endgenerate

    // ---------------------------------------------------------------------
    // Instruction-boundary controller.
    // ---------------------------------------------------------------------
    always @(posedge clk or negedge execution_reset_n) begin
        if (!execution_reset_n) begin
            core_state_q       <= CORE_READY;
            boot_phase_q       <= BOOT_SP;
            architectural_pc_q <= 32'b0;
            reset_vector_q     <= 32'b0;
            exception_number_q <= 9'b0;
            exception_priority_q <= 9'b0;
            exception_frame_index_q <= 4'b0;
            exception_frame_pointer_q <= 32'b0;
            exception_return_pc_q <= 32'b0;
            exception_saved_xpsr_q <= 32'b0;
            exception_return_value_q <= 32'hFFFF_FFFF;
            exception_restore_pc_q <= 32'b0;
            exception_restore_xpsr_q <= 32'b0;
            exception_return_to_handler_q <= 1'b0;
            exception_return_to_psp_q <= 1'b0;
            exception_return_aligned_q <= 1'b0;
            fault_return_pc_q <= 32'b0;
            primask_q          <= 32'b0;
            faultmask_q        <= 32'b0;
            basepri_q          <= 32'b0;
            control_q          <= 8'b0;
            event_q            <= 1'b0;
            sleep_q            <= 1'b0;
            fault_q            <= 1'b0;
            lockup_q           <= 1'b0;
            debug_halted_q     <= 1'b0;
            debug_halt_pending_q <= 1'b0;
            debug_step_active_q <= 1'b0;
            debug_step_waiting_q <= 1'b0;
            exclusive_valid_q  <= 1'b0;
            exclusive_address_q <= 32'b0;
            multi_reglist_q    <= 16'b0;
            multi_index_q      <= 5'b0;
            multi_count_q      <= 5'b0;
            multi_address_mode_q <= 2'b0;
            multi_address_q    <= 32'b0;
            multi_start_address_q <= 32'b0;
            multi_pc_load_q    <= 1'b0;
            multi_pc_value_q   <= 32'b0;
            dual_address_q     <= 32'b0;
            dual_wb_value_q    <= 32'b0;
            dual_base_q        <= 4'b0;
            dual_rd_q          <= 4'b0;
            dual_rt2_q         <= 4'b0;
            dual_is_load_q     <= 1'b0;
            dual_writeback_q   <= 1'b0;
            ex_rd_q            <= 4'b0;
            ex_rn_q            <= 4'b0;
            ex_mem_size_q      <= 2'b0;
            ex_mem_signed_q    <= 1'b0;
            ex_writeback_q     <= 1'b0;
            ex_is_exclusive_q  <= 1'b0;
            mem_address_q      <= 32'b0;
            mem_wb_value_q     <= 32'b0;
            mem_is_load_q      <= 1'b0;
            mem_branch_table_q <= 1'b0;
            long_product_q     <= 32'b0;
            long_result_low_q  <= 32'b0;
            long_result_high_q <= 32'b0;
            long_rd_lo_q       <= 4'b0;
            long_rd_hi_q       <= 4'b0;
            long_accumulate_q  <= 1'b0;
        end else begin
            event_q <= event_in | event_q;

            // Debug state is entered and left only at instruction boundaries.
            // A halt request that arrives during a multi-cycle transfer is
            // remembered until the transfer returns to CORE_READY.
            if (debug_resume_request) begin
                debug_halted_q      <= 1'b0;
                debug_halt_pending_q <= 1'b0;
                debug_step_active_q <= 1'b0;
                debug_step_waiting_q <= 1'b0;
            end else if (debug_step_request && debug_halted_q) begin
                debug_halted_q       <= 1'b0;
                debug_halt_pending_q <= 1'b0;
                debug_step_active_q  <= 1'b1;
                debug_step_waiting_q <= 1'b0;
            end else begin
                if ((debug_halt_request || debug_event_halt) &&
                    !debug_halted_q && !debug_step_active_q)
                    debug_halt_pending_q <= 1'b1;

                if (debug_step_active_q && instruction_accept) begin
                    debug_step_active_q  <= 1'b0;
                    debug_step_waiting_q <= 1'b1;
                end else if (debug_step_waiting_q &&
                             (core_state_q == CORE_READY)) begin
                    debug_halted_q       <= 1'b1;
                    debug_step_waiting_q <= 1'b0;
                end

                if (debug_halt_pending_q &&
                    (core_state_q == CORE_READY)) begin
                    debug_halted_q       <= 1'b1;
                    debug_halt_pending_q <= 1'b0;
                end
            end

            if (debug_write_pc)
                architectural_pc_q <= {debug_reg_write_data[31:1], 1'b0};

            if (debug_write_special) begin
                control_q          <= debug_reg_write_data[31:24];
                faultmask_q        <= {24'b0,
                                       debug_reg_write_data[23:16]};
                basepri_q          <= {24'b0,
                                       debug_reg_write_data[15:8]};
                primask_q          <= {24'b0,
                                       debug_reg_write_data[7:0]};
            end

            // Reset-vector boot uses the instruction port before normal fetch.
            case (boot_phase_q)
                BOOT_SP: begin
                    if (bus_error) begin
                        fault_q  <= 1'b1;
                        lockup_q <= 1'b1;
                    end else if (bus_done) begin
                        boot_phase_q <= BOOT_PC;
                    end
                end
                BOOT_PC: begin
                    if (bus_error) begin
                        fault_q  <= 1'b1;
                        lockup_q <= 1'b1;
                    end else if (bus_done) begin
                        reset_vector_q <= {bus_read_data[31:1], 1'b0};
                        architectural_pc_q <= {bus_read_data[31:1], 1'b0};
                        boot_phase_q <= BOOT_RUN;
                        if (!bus_read_data[0]) begin
                            fault_q  <= 1'b1;
                            lockup_q <= 1'b1;
                        end
                    end
                end
                default: begin
                    if (fetch_error) begin
                        fault_q  <= 1'b1;
                        lockup_q <= 1'b1;
                    end
                end
            endcase

            case (core_state_q)
                CORE_READY: begin
                    if (!exception_select_valid &&
                        !(exception_return_request && exception_return_valid) &&
                        !debug_blocks_execution &&
                        !mpu_instruction_fault && !mpu_data_fault &&
                        instruction_valid && (boot_phase_q == BOOT_RUN)) begin
                        if (ppb_unprivileged_write_fault) begin
                            fault_q <= 1'b1;
                            if (current_exception == 9'd3)
                                lockup_q <= 1'b1;
                        end else if ((dec_illegal || dec_unpredictable ||
                             dec_unsupported) &&
                            condition_passed) begin
                            fault_q      <= 1'b1;
                            if (current_exception == 9'd3)
                                lockup_q <= 1'b1;
                        end else if ((dec_system_operation == M3_SYS_BKPT ||
                                      dec_system_operation == M3_SYS_UDF) &&
                                     condition_passed) begin
                            fault_q      <= 1'b1;
                            if (current_exception == 9'd3)
                                lockup_q <= 1'b1;
                        end else if (exception_return_request &&
                                     !exception_return_valid) begin
                            fault_q <= 1'b1;
                            if (current_exception == 9'd3)
                                lockup_q <= 1'b1;
                        end else if (condition_passed) begin
                            fault_return_pc_q <= instruction_pc;
                            architectural_pc_q <= next_instruction_pc;

                            if (branch_redirect) begin
                                architectural_pc_q <= {branch_target[31:1], 1'b0};
                                if (is_register_branch &&
                                    !register_branch_target[0]) begin
                                    fault_q      <= 1'b1;
                                    lockup_q     <= 1'b1;
                                    core_state_q <= CORE_LOCKUP;
                                end
                            end

                            // MSR and CPS update architectural control state.
                            if (dec_system_operation == M3_SYS_MSR && msr_privileged) begin
                                case (dec_special_register)
                                    8'd16: primask_q <= {31'b0, msr_source_value[0]};
                                    8'd17: basepri_q <= {24'b0,
                                                         msr_source_value[7:0]};
                                    8'd18: begin
                                        if ((basepri_q[7:0] == 8'b0) ||
                                            (msr_source_value[7:0] <
                                             basepri_q[7:0]))
                                            basepri_q <= {24'b0,
                                                          msr_source_value[7:0]};
                                    end
                                    8'd19: faultmask_q <= {31'b0,
                                                           msr_source_value[0]};
                                    8'd20: control_q[1:0] <=
                                        msr_source_value[1:0];
                                    default: begin end
                                endcase
                            end

                            if (dec_system_operation == M3_SYS_CPS &&
                                ((current_exception != 9'b0) ||
                                 !control_q[0])) begin
                                if (dec_imm32[1])
                                    primask_q <= {31'b0, dec_imm32[0]};
                                if (dec_imm32[2])
                                    faultmask_q <= {31'b0, dec_imm32[0]};
                            end

                            if (dec_system_operation == M3_SYS_WFI)
                                sleep_q <= 1'b1;
                            if (dec_system_operation == M3_SYS_WFE)
                                sleep_q <= !event_q;
                            if (dec_system_operation == M3_SYS_SEV)
                                event_q <= 1'b1;
                            if (dec_system_operation == M3_SYS_CLREX)
                                exclusive_valid_q <= 1'b0;

                            if (is_div_instruction) begin
                                // Writeback occurs after the iterative divider
                                // completes, so capture the destination now.
                                ex_rd_q <= dec_rd;
                                core_state_q <= CORE_DIVIDE;
                            end else if (is_mul_instruction &&
                                         dec_result_is_64bit) begin
                                long_product_q <= multiplier_result[31:0];
                                long_result_low_q <= multiplier_result[31:0];
                                long_result_high_q <= multiplier_result[63:32];
                                long_rd_lo_q <= dec_rd;
                                long_rd_hi_q <= dec_rt2;
                                long_accumulate_q <= dec_multiply_accumulate;
                                core_state_q <= CORE_LONG_LOW;
                            end else if (is_multi_instruction) begin
                                multi_reglist_q <= dec_reglist;
                                multi_index_q   <= 5'd0;
                                multi_base_q    <= dec_rn;
                                multi_count_q   <= count_register_list(dec_reglist);
                                multi_address_mode_q <= dec_address_mode;
                                multi_is_load_q <= dec_is_load;
                                multi_writeback_q <= dec_writeback;
                                multi_original_base_q <= rf_data_a;
                                multi_pc_load_q <= 1'b0;
                                if (dec_address_mode == M3_ADDR_DECREMENT_BEFORE)
                                    multi_start_address_q <=
                                        rf_data_a -
                                        (count_register_list(dec_reglist) * 4);
                                else
                                    multi_start_address_q <= rf_data_a;
                                multi_address_q <=
                                    (dec_address_mode == M3_ADDR_DECREMENT_BEFORE)
                                    ? rf_data_a -
                                      (count_register_list(dec_reglist) * 4)
                                    : rf_data_a;
                                core_state_q <= CORE_MULTI_SCAN;
                            end else if (dec_is_dual) begin
                                dual_address_q <= scalar_bus_address;
                                dual_wb_value_q <= memory_writeback_value_comb;
                                dual_base_q <= dec_rn;
                                dual_rd_q <= dec_rd;
                                dual_rt2_q <= dec_rt2;
                                dual_is_load_q <= dec_is_load;
                                dual_writeback_q <= dec_writeback;
                                core_state_q <= CORE_DUAL_FIRST;
                            end else if (scalar_ppb_access) begin
                                // SCS reads and writes complete in this
                                // instruction-boundary cycle.
                                core_state_q <= CORE_READY;
                            end else if (is_load_or_store &&
                                         !(dec_is_exclusive && dec_is_store &&
                                           !exclusive_monitor_match)) begin
                                ex_rd_q        <= dec_rd;
                                ex_rn_q        <= dec_rn;
                                ex_mem_size_q  <= dec_mem_size;
                                ex_mem_signed_q <= dec_mem_signed;
                                ex_writeback_q <= dec_writeback;
                                mem_address_q  <= scalar_bus_address;
                                mem_wb_value_q <= memory_writeback_value_comb;
                                mem_is_load_q  <= dec_is_load;
                                mem_branch_table_q <=
                                    (dec_branch_kind == M3_BR_TABLE);
                                mem_tbh_q <= dec_branch_table_halfword;
                                ex_is_exclusive_q <= dec_is_exclusive;
                                core_state_q <= CORE_MEMORY;
                            end else if (dec_is_exclusive && dec_is_store &&
                                         !exclusive_monitor_match) begin
                                // A failed STREX consumes the local monitor
                                // even though it performs no bus transaction.
                                exclusive_valid_q <= 1'b0;
                            end

                            // STREX with a failed monitor is an immediate
                            // instruction that reports failure in Rd.
                        end else begin
                            // A condition-failed instruction has no
                            // architectural effect, but it still retires and
                            // advances ITSTATE and the architectural PC.
                            architectural_pc_q <= next_instruction_pc;
                        end
                    end

                    if (exception_select_valid &&
                        (boot_phase_q == BOOT_RUN) &&
                        !debug_blocks_execution) begin
                        exception_number_q <= exception_select_number;
                        exception_priority_q <= exception_select_priority;
                        exception_frame_index_q <= 4'd0;
                        exception_frame_pointer_q <=
                            (active_sp - 32'd32) & 32'hFFFF_FFF8;
                        exception_return_pc_q <= architectural_pc_q;
                        exception_saved_xpsr_q <= {
                            xpsr_value[31:10], active_sp[2], xpsr_value[8:0]
                        };
                        exception_return_value_q <=
                            (current_exception == 9'b0)
                            ? (control_q[1] ?
                               `M3_EXC_RETURN_THREAD_PSP :
                               `M3_EXC_RETURN_THREAD_MSP)
                            : `M3_EXC_RETURN_HANDLER_MSP;
                        core_state_q <= CORE_EXC_STACK_START;
                    end else if (exception_return_request &&
                                 exception_return_valid) begin
                        exception_return_value_q <= branch_target;
                        exception_frame_index_q <= 4'd0;
                        exception_frame_pointer_q <=
                            branch_target[3:0] == 4'hD
                            ? sp_process_value : sp_main_value;
                        exception_return_to_handler_q <=
                            branch_target[3:0] == 4'h1;
                        exception_return_to_psp_q <= branch_target[2];
                        exception_restore_pc_q <= 32'b0;
                        exception_restore_xpsr_q <= 32'b0;
                        core_state_q <= CORE_EXC_UNSTACK_START;
                    end
                end

                CORE_MEMORY: begin
                    if (bus_error) begin
                        fault_q      <= 1'b1;
                        lockup_q     <= 1'b1;
                        core_state_q <= CORE_LOCKUP;
                    end else if (bus_done) begin
                        if (load_exception_return_candidate) begin
                            if (load_exception_return_valid) begin
                                exception_return_value_q <= loaded_value_comb;
                                exception_frame_index_q <= 4'd0;
                                exception_frame_pointer_q <=
                                    (loaded_value_comb[3:0] == 4'hD)
                                    ? sp_process_value : sp_main_value;
                                exception_return_to_handler_q <=
                                    (loaded_value_comb[3:0] == 4'h1);
                                exception_return_to_psp_q <=
                                    loaded_value_comb[2];
                                exception_restore_pc_q <= 32'b0;
                                exception_restore_xpsr_q <= 32'b0;
                                core_state_q <= CORE_EXC_UNSTACK_START;
                            end else begin
                                fault_q <= 1'b1;
                                core_state_q <= CORE_READY;
                            end
                        end else if (dec_branch_kind == M3_BR_TABLE &&
                                     mem_branch_table_q)
                            architectural_pc_q <= {table_branch_target[31:1],
                                                   1'b0};
                        else if (mem_is_load_q && (ex_rd_q == 4'hF))
                            architectural_pc_q <=
                                {loaded_value_comb[31:1], 1'b0};

                        if (ex_is_exclusive_q && mem_is_load_q) begin
                            exclusive_valid_q   <= 1'b1;
                            exclusive_address_q <= mem_address_q;
                        end else if (ex_is_exclusive_q) begin
                            exclusive_valid_q <= 1'b0;
                        end

                        if (!load_exception_return_candidate &&
                            mem_is_load_q && ex_writeback_q)
                            core_state_q <= CORE_MEMORY_WB;
                        else if (!load_exception_return_candidate)
                            core_state_q <= CORE_READY;
                    end
                end

                CORE_MEMORY_WB: begin
                    core_state_q <= CORE_READY;
                end

                CORE_DUAL_FIRST: begin
                    if (bus_error) begin
                        fault_q      <= 1'b1;
                        core_state_q <= CORE_READY;
                    end else if (mpu_data_fault) begin
                        architectural_pc_q <= fault_return_pc_q;
                        core_state_q <= CORE_READY;
                    end else if (bus_done) begin
                        core_state_q <= CORE_DUAL_SECOND;
                    end
                end

                CORE_DUAL_SECOND: begin
                    if (bus_error) begin
                        fault_q      <= 1'b1;
                        core_state_q <= CORE_READY;
                    end else if (mpu_data_fault) begin
                        architectural_pc_q <= fault_return_pc_q;
                        core_state_q <= CORE_READY;
                    end else if (bus_done) begin
                        core_state_q <= dual_writeback_q
                                      ? CORE_DUAL_WB : CORE_READY;
                    end
                end

                CORE_DUAL_WB: begin
                    core_state_q <= CORE_READY;
                end

                CORE_MULTI_SCAN: begin
                    if (multi_index_q >= 5'd16) begin
                        if (multi_writeback_q)
                            core_state_q <= CORE_MULTI_WB;
                        else
                            core_state_q <= CORE_READY;
                    end else if (multi_reglist_q[multi_index_q]) begin
                        if (mpu_data_fault) begin
                            architectural_pc_q <= fault_return_pc_q;
                            core_state_q <= CORE_READY;
                        end else begin
                            core_state_q <= CORE_MULTI_WAIT;
                        end
                    end else begin
                        multi_index_q <= multi_index_q + 5'd1;
                    end
                end

                CORE_MULTI_WAIT: begin
                    if (bus_error) begin
                        fault_q      <= 1'b1;
                        lockup_q     <= 1'b1;
                        core_state_q <= CORE_LOCKUP;
                    end else if (bus_done) begin
                        if (multi_is_load_q && multi_index_q == 4'd15) begin
                            multi_pc_value_q <= bus_read_data;
                            multi_pc_load_q  <= 1'b1;
                        end
                        multi_index_q <= multi_index_q + 5'd1;
                        multi_address_q <= multi_address_q + 32'd4;
                        core_state_q <= CORE_MULTI_SCAN;
                    end
                end

                CORE_MULTI_WB: begin
                    // A loaded PC is released only after all stack data has
                    // been consumed and the base pointer has advanced.
                    core_state_q <= CORE_READY;
                end

                CORE_DIVIDE: begin
                    if (div_done)
                        core_state_q <= CORE_READY;
                end

                CORE_LONG_ACC: begin
                    // This state captured the two product halves. Accumulation
                    // uses the register values selected for the long result on
                    // the following cycle by the arithmetic below.
                    long_result_low_q <= long_product_q +
                                         rf_data_c;
                    core_state_q <= CORE_LONG_LOW;
                end

                CORE_LONG_LOW: begin
                    core_state_q <= CORE_LONG_HIGH;
                end

                CORE_LONG_HIGH: begin
                    core_state_q <= CORE_READY;
                end

                CORE_EXC_STACK_START: begin
                    if (bus_error) begin
                        fault_q      <= 1'b1;
                        lockup_q     <= 1'b1;
                        core_state_q <= CORE_LOCKUP;
                    end else if (bus_done) begin
                        if (exception_frame_index_q == 4'd7) begin
                            exception_frame_index_q <= 4'd0;
                            core_state_q <= CORE_EXC_VECTOR;
                        end else begin
                            exception_frame_index_q <=
                                exception_frame_index_q + 4'd1;
                        end
                    end
                end

                CORE_EXC_VECTOR: begin
                    if (bus_error) begin
                        fault_q      <= 1'b1;
                        lockup_q     <= 1'b1;
                        core_state_q <= CORE_LOCKUP;
                    end else if (bus_done) begin
                        architectural_pc_q <= {bus_read_data[31:1], 1'b0};
                        control_q[1] <= 1'b0;
                        core_state_q <= CORE_READY;
                    end
                end

                CORE_EXC_UNSTACK_START: begin
                    if (bus_error) begin
                        fault_q      <= 1'b1;
                        lockup_q     <= 1'b1;
                        core_state_q <= CORE_LOCKUP;
                    end else if (bus_done) begin
                        if (exception_frame_index_q == 4'd6) begin
                            exception_restore_pc_q <= bus_read_data;
                            exception_frame_index_q <= 4'd7;
                        end else if (exception_frame_index_q == 4'd7) begin
                            exception_restore_xpsr_q <= bus_read_data;
                            architectural_pc_q <=
                                {exception_restore_pc_q[31:1], 1'b0};
                            control_q[1] <= exception_return_to_psp_q;
                            core_state_q <= CORE_READY;
                        end else begin
                            exception_frame_index_q <=
                                exception_frame_index_q + 4'd1;
                        end
                    end
                end

                CORE_LOCKUP: begin
                    lockup_q <= 1'b1;
                end

                default: core_state_q <= CORE_READY;
            endcase

            if (event_in)
                sleep_q <= 1'b0;
            if (irq != 16'b0)
                sleep_q <= 1'b0;
        end
    end
endmodule
