`timescale 1ns/1ps

// System Control Block subset for the educational Cortex-M3 core.
//
// Register offsets are relative to the ARMv7-M SCS base, 0xE000E000.
// Write-one-to-clear fault bits and AIRCR's VECTKEY protection are retained
// because those rules are commonly relied on by startup code and kernels.
module m3_scb #(
    parameter [31:0] CPUID_VALUE = 32'h410FC231
) (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        write_enable,
    input  wire [11:0] register_offset,
    input  wire [31:0] write_data,
    input  wire [3:0]  write_strobes,
    output reg  [31:0] read_data,

    input  wire [8:0]  current_exception,
    input  wire [8:0]  pending_exception,
    input  wire        rettobase,

    input  wire        fault_status_set,
    input  wire [31:0] cfsr_set_value,
    input  wire [31:0] hfsr_set_value,
    input  wire [31:0] mmfar_value,
    input  wire        mmfar_valid,
    input  wire        mmfar_valid_clear,
    input  wire        memfault_set,
    input  wire [31:0] bfar_value,
    input  wire        bfar_valid,

    output wire [31:0] vtor,
    output wire [2:0]  priority_group,
    output wire        sysresetreq,
    output wire        sleeponexit,
    output wire        sleepdeep,
    output wire        sevonevent,
    output wire [2:0]  fault_enables,
    output wire [23:0] shpr_priorities,
    output wire [31:0] shcsr_value,
    output wire [31:0] cfsr_value,
    output wire        memfault_pending,
    output wire        memfault_active
);
    localparam [11:0] CPUID_OFFSET  = 12'hD00;
    localparam [11:0] ICSR_OFFSET   = 12'hD04;
    localparam [11:0] VTOR_OFFSET   = 12'hD08;
    localparam [11:0] AIRCR_OFFSET  = 12'hD0C;
    localparam [11:0] SCR_OFFSET    = 12'hD10;
    localparam [11:0] CCR_OFFSET    = 12'hD14;
    localparam [11:0] SHPR1_OFFSET  = 12'hD18;
    localparam [11:0] SHPR2_OFFSET  = 12'hD1C;
    localparam [11:0] SHPR3_OFFSET  = 12'hD20;
    localparam [11:0] SHCSR_OFFSET  = 12'hD24;
    localparam [11:0] CFSR_OFFSET   = 12'hD28;
    localparam [11:0] HFSR_OFFSET   = 12'hD2C;
    localparam [11:0] MMFAR_OFFSET  = 12'hD34;
    localparam [11:0] BFAR_OFFSET   = 12'hD38;
    localparam [11:0] AFSR_OFFSET   = 12'hD3C;
    localparam [11:0] CPACR_OFFSET  = 12'hD88;

    reg [31:0] vtor_q;
    reg [31:0] aircr_q;
    reg [31:0] scr_q;
    reg [31:0] ccr_q;
    reg [31:0] shpr1_q;
    reg [31:0] shpr2_q;
    reg [31:0] shpr3_q;
    reg [31:0] shcsr_q;
    reg [31:0] cfsr_q;
    reg [31:0] hfsr_q;
    reg [31:0] mmfar_q;
    reg [31:0] bfar_q;
    reg [31:0] afsr_q;
    reg [31:0] cpacr_q;

    wire [31:0] aircr_write_value =
        (write_data[31:16] == 16'h05FA) ? write_data : aircr_q;

    assign vtor            = vtor_q;
    assign priority_group  = aircr_q[10:8];
    assign sysresetreq     = aircr_q[2];
    assign sleeponexit     = scr_q[1];
    assign sleepdeep       = scr_q[2];
    assign sevonevent      = scr_q[4];
    assign fault_enables   = shcsr_q[18:16];
    assign shpr_priorities = {shpr3_q[23:0],
                              shpr2_q[23:0],
                              shpr1_q[23:0]};
    assign shcsr_value     = shcsr_q;
    assign cfsr_value      = cfsr_q;
    assign memfault_pending = shcsr_q[13];
    assign memfault_active  = shcsr_q[0];

    always @* begin
        case (register_offset)
            CPUID_OFFSET: read_data = CPUID_VALUE;
            ICSR_OFFSET: begin
                // VECTACTIVE and VECTPENDING are the useful fields for this
                // subset. The pending input carries the selected exception
                // number rather than a sparse set of alias bits.
                read_data = {11'b0, pending_exception,
                             rettobase, 2'b0, current_exception};
            end
            VTOR_OFFSET: read_data = vtor_q;
            AIRCR_OFFSET: begin
                // VECTKEY and SYSRESETREQ are write-only and read as zero.
                read_data = {16'b0, aircr_q[15:3], 1'b0,
                             aircr_q[1:0]};
            end
            SCR_OFFSET: read_data = scr_q;
            CCR_OFFSET: read_data = ccr_q;
            SHPR1_OFFSET: read_data = shpr1_q;
            SHPR2_OFFSET: read_data = shpr2_q;
            SHPR3_OFFSET: read_data = shpr3_q;
            SHCSR_OFFSET: read_data = shcsr_q;
            CFSR_OFFSET: read_data = cfsr_q;
            HFSR_OFFSET: read_data = hfsr_q;
            MMFAR_OFFSET: read_data = mmfar_q;
            BFAR_OFFSET: read_data = bfar_q;
            AFSR_OFFSET: read_data = afsr_q;
            CPACR_OFFSET: read_data = cpacr_q;
            default: read_data = 32'b0;
        endcase
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            vtor_q  <= 32'b0;
            aircr_q <= 32'b0;
            scr_q   <= 32'b0;
            ccr_q   <= 32'h0000_0200; // STKALIGN defaults to 8-byte frames.
            shpr1_q <= 32'b0;
            shpr2_q <= 32'b0;
            shpr3_q <= 32'b0;
            shcsr_q <= 32'b0;
            cfsr_q  <= 32'b0;
            hfsr_q  <= 32'b0;
            mmfar_q <= 32'b0;
            bfar_q  <= 32'b0;
            afsr_q  <= 32'b0;
            cpacr_q <= 32'b0;
        end else begin
            // Fault status bits are additive externally and W1C from software.
            if (fault_status_set) begin
                cfsr_q <= cfsr_q | cfsr_set_value |
                          (mmfar_valid ? 32'h0000_0080 : 32'b0);
                hfsr_q <= hfsr_q | hfsr_set_value;
            end
            if (mmfar_valid)
                cfsr_q[7] <= 1'b1;
            if (mmfar_valid_clear)
                cfsr_q[7] <= 1'b0;
            if (memfault_set)
                shcsr_q[13] <= 1'b1;
            if (current_exception == 9'd4) begin
                shcsr_q[13] <= 1'b0;
                shcsr_q[0]  <= 1'b1;
            end else if (memfault_active && (current_exception != 9'd4)) begin
                shcsr_q[0] <= 1'b0;
            end

            if (write_enable) begin
                case (register_offset)
                    VTOR_OFFSET: begin
                        if (write_strobes[0]) vtor_q[7:0]   <= write_data[7:0] & 8'h80;
                        if (write_strobes[1]) vtor_q[15:8]  <= write_data[15:8];
                        if (write_strobes[2]) vtor_q[23:16] <= write_data[23:16];
                        if (write_strobes[3]) vtor_q[31:24] <= write_data[31:24];
                    end
                    AIRCR_OFFSET: begin
                        if (write_data[31:16] == 16'h05FA) begin
                            aircr_q[15:3] <= aircr_write_value[15:3];
                            aircr_q[2]    <= aircr_write_value[2];
                            aircr_q[1:0]  <= aircr_write_value[1:0];
                        end
                    end
                    SCR_OFFSET: scr_q <= write_data & 32'h0000_0016;
                    CCR_OFFSET: ccr_q <= (write_data & 32'h0000_0339) |
                                         32'h0000_0200;
                    SHPR1_OFFSET: shpr1_q <= write_data & 32'hFFFF_FFFF;
                    SHPR2_OFFSET: shpr2_q <= write_data & 32'hFFFF_FFFF;
                    SHPR3_OFFSET: shpr3_q <= write_data & 32'hFFFF_FFFF;
                    SHCSR_OFFSET: shcsr_q <=
                        (shcsr_q & ~32'h0007_2001) |
                        (write_data & 32'h0007_2001);
                    CFSR_OFFSET: begin
                        cfsr_q[7:0] <=
                            ((cfsr_q[7:0] & ~write_data[7:0]) |
                             (fault_status_set ? cfsr_set_value[7:0] : 8'b0) |
                             (mmfar_valid ? 8'h80 : 8'h00)) &
                            ~{7'b0, mmfar_valid_clear};
                        cfsr_q[31:8] <=
                            (cfsr_q[31:8] & ~write_data[31:8]) |
                            (fault_status_set ?
                             cfsr_set_value[31:8] : 24'b0);
                    end
                    HFSR_OFFSET: hfsr_q <= (hfsr_q &
                        ~write_data) | (fault_status_set ?
                                        hfsr_set_value : 32'b0);
                    MMFAR_OFFSET: mmfar_q <= write_data;
                    BFAR_OFFSET: bfar_q <= write_data;
                    AFSR_OFFSET: afsr_q <= write_data;
                    CPACR_OFFSET: cpacr_q <= write_data & 32'h00F0_0000;
                    default: begin end
                endcase
            end

            if (mmfar_valid)
                mmfar_q <= mmfar_value;
            if (bfar_valid)
                bfar_q <= bfar_value;
        end
    end
endmodule

