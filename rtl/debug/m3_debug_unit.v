`timescale 1ns/1ps

// Minimal halting-debug controller exposed on APB.
//
// This block owns the CoreDebug registers and translates DCRSR writes into
// one-cycle core-register transfer commands. The core remains responsible for
// applying architectural register writes and returning DCRDR read data.
module m3_debug_unit (
    input  wire        clk,
    input  wire        reset_n,

    // APB slave interface.
    input  wire [31:0] paddr,
    input  wire [31:0] pwdata,
    input  wire        psel,
    input  wire        penable,
    input  wire        pwrite,
    input  wire [3:0]  pstrb,
    output wire        pready,
    output reg  [31:0] prdata,
    output wire        pslverr,

    // Core status.
    input  wire        core_halted,
    input  wire        core_lockup,
    input  wire        core_sleep,
    input  wire        core_retire,
    input  wire        core_reg_ready,
    input  wire [31:0] core_reg_data,
    input  wire        debug_event_valid,

    // Core control and debug register-transfer interface.
    output wire        halt_request,
    output reg         resume_request,
    output reg         step_request,
    output reg         reg_access_valid,
    output reg         reg_access_write,
    output reg  [6:0]  reg_selector,
    output reg  [31:0] reg_write_data,

    // DEMCR state exported for FPB, DWT, trace, and exception integration.
    output wire        debug_enable,
    output wire        trace_enable,
    output wire        monitor_enable,
    output wire        monitor_pending,
    output wire        monitor_step,
    output wire        monitor_request,
    output wire [10:0] vector_catch
);
    localparam [11:0] DHCSR_ADDRESS = 12'hDF0;
    localparam [11:0] DCRSR_ADDRESS = 12'hDF4;
    localparam [11:0] DCRDR_ADDRESS = 12'hDF8;
    localparam [11:0] DEMCR_ADDRESS = 12'hDFC;
    localparam [15:0] DEBUG_KEY     = 16'hA05F;

    reg        debug_enable_q;
    reg        halt_control_q;
    reg        step_control_q;
    reg        mask_interrupts_q;
    reg [31:0] demcr_q;
    reg [31:0] dcrdr_q;
    reg        reg_data_ready_q;
    reg        reset_status_q;
    reg        retire_status_q;
    reg        halt_request_q;

    wire [11:0] access_offset = paddr[11:0];
    wire        access_active = psel && penable;
    wire        access_mapped =
        (access_offset == DHCSR_ADDRESS) ||
        (access_offset == DCRSR_ADDRESS) ||
        (access_offset == DCRDR_ADDRESS) ||
        (access_offset == DEMCR_ADDRESS);
    wire        dhcsr_write_valid =
        access_active && pwrite &&
        (access_offset == DHCSR_ADDRESS) &&
        (pwdata[31:16] == DEBUG_KEY);
    wire [31:0] dhcsr_read_value = {
        6'b0,
        reset_status_q,       // S_RESET_ST
        retire_status_q,      // S_RETIRE_ST
        4'b0,
        core_lockup,          // S_LOCKUP
        core_sleep,           // S_SLEEP
        core_halted,          // S_HALT
        reg_data_ready_q,     // S_REGRDY
        10'b0,
        2'b0,
        mask_interrupts_q,
        step_control_q,
        halt_control_q,
        debug_enable_q
    };

    assign halt_request = halt_request_q;
    assign debug_enable = debug_enable_q;
    assign trace_enable = demcr_q[24];
    assign monitor_enable = demcr_q[16];
    assign monitor_pending = demcr_q[17];
    assign monitor_step = demcr_q[18];
    assign monitor_request = demcr_q[19];
    assign vector_catch = {
        demcr_q[10:4],
        3'b000,
        demcr_q[0]
    };

    assign pslverr = access_active &&
                     (!access_mapped ||
                      ((access_offset == DCRSR_ADDRESS) ||
                       (access_offset == DCRDR_ADDRESS)) &&
                      !core_halted);
    assign pready = access_active;

    always @* begin
        case (access_offset)
            DHCSR_ADDRESS: prdata = dhcsr_read_value;
            DCRSR_ADDRESS: prdata = 32'b0; // Write-only register.
            DCRDR_ADDRESS: prdata = dcrdr_q;
            DEMCR_ADDRESS: prdata = demcr_q & 32'h010F_07F1;
            default:       prdata = 32'b0;
        endcase
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            debug_enable_q   <= 1'b0;
            halt_control_q   <= 1'b0;
            step_control_q   <= 1'b0;
            mask_interrupts_q <= 1'b0;
            demcr_q          <= 32'b0;
            dcrdr_q          <= 32'b0;
            reg_data_ready_q <= 1'b0;
            reset_status_q   <= 1'b1;
            retire_status_q  <= 1'b0;
            halt_request_q   <= 1'b0;
            resume_request   <= 1'b0;
            step_request     <= 1'b0;
            reg_access_valid <= 1'b0;
            reg_access_write <= 1'b0;
            reg_selector     <= 7'b0;
            reg_write_data   <= 32'b0;
        end else begin
            halt_request_q   <= 1'b0;
            resume_request   <= 1'b0;
            step_request     <= 1'b0;

            if (core_retire)
                retire_status_q <= 1'b1;

            // FPB, DWT, and vector-catch events are converted into a halt
            // request only while halting debug is enabled.
            if (debug_enable_q && debug_event_valid && !core_halted) begin
                halt_request_q <= 1'b1;
                halt_control_q <= 1'b1;
            end

            if (reg_access_valid && core_reg_ready) begin
                if (!reg_access_write)
                    dcrdr_q <= core_reg_data;
                reg_access_valid <= 1'b0;
                reg_data_ready_q <= 1'b1;
            end

            if (access_active) begin
                case (access_offset)
                    DHCSR_ADDRESS: begin
                        if (pwrite) begin
                            if (dhcsr_write_valid) begin
                                debug_enable_q <= pwdata[0];
                                // C_DEBUGEN gates every other control bit.
                                if (pwdata[0]) begin
                                    step_control_q <= pwdata[2];
                                    mask_interrupts_q <= pwdata[3];
                                    halt_control_q <= pwdata[1];

                                    if (!pwdata[1] && pwdata[2] &&
                                        core_halted) begin
                                        step_request <= 1'b1;
                                    end else if (!pwdata[1] && core_halted) begin
                                        resume_request <= 1'b1;
                                    end else if (pwdata[1] && !core_halted) begin
                                        halt_request_q <= 1'b1;
                                    end
                                end
                            end
                        end else begin
                            // Both status bits clear when software reads DHCSR.
                            reset_status_q <= 1'b0;
                            retire_status_q <= 1'b0;
                        end
                    end

                    DCRDR_ADDRESS: begin
                        if (pwrite) begin
                            if (pstrb[0]) dcrdr_q[7:0]   <= pwdata[7:0];
                            if (pstrb[1]) dcrdr_q[15:8]  <= pwdata[15:8];
                            if (pstrb[2]) dcrdr_q[23:16] <= pwdata[23:16];
                            if (pstrb[3]) dcrdr_q[31:24] <= pwdata[31:24];
                        end
                    end

                    DCRSR_ADDRESS: begin
                        if (pwrite && core_halted) begin
                            reg_access_valid <= 1'b1;
                            reg_access_write <= pwdata[16];
                            reg_selector <= pwdata[6:0];
                            reg_write_data <= dcrdr_q;
                            reg_data_ready_q <= 1'b0;
                        end
                    end

                    DEMCR_ADDRESS: begin
                        if (pwrite) begin
                            if (pstrb[0]) demcr_q[7:0] <= pwdata[7:0];
                            if (pstrb[1]) demcr_q[15:8] <= pwdata[15:8];
                            if (pstrb[2]) demcr_q[23:16] <= pwdata[23:16];
                            if (pstrb[3]) demcr_q[31:24] <= pwdata[31:24];
                        end
                    end

                    default: begin end
                endcase
            end
        end
    end
endmodule

