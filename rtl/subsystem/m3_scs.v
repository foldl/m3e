`timescale 1ns/1ps

// System Control Space for the educational Cortex-M3.
//
// This block combines the small SCB register subset, 16 external interrupt
// lines, and SysTick. All register addresses are offsets from 0xE000E000.
// Software-visible fields that are unimplemented read as zero.
module m3_scs (
    input  wire         clk,
    input  wire         reset_n,

    input  wire [15:0]  irq,
    input  wire         write_enable,
    input  wire [11:0]  register_offset,
    input  wire [31:0]  write_data,
    input  wire [3:0]   write_strobes,
    output reg  [31:0]  read_data,

    input  wire [8:0]   current_exception,
    input  wire         exception_enter_enable,
    input  wire [8:0]   exception_enter_number,
    input  wire         exception_exit_enable,
    input  wire [8:0]   exception_exit_number,
    input  wire         svcall_set,
    input  wire         hardfault_set,
    input  wire [31:0]  cfsr_set,
    input  wire [31:0]  hfsr_set,

    output wire [31:0]  vtor,
    output wire [31:0]  shpr1,
    output wire [31:0]  shpr2,
    output wire [31:0]  shpr3,
    output wire [31:0]  ccr,
    output wire         nmi_pending,
    output wire         hardfault_pending,
    output wire         svcall_pending,
    output wire         pendsv_pending,
    output wire         systick_pending,
    output wire [15:0]  enabled_irq,
    output wire [15:0]  pending_irq,
    output wire [15:0]  active_irq,
    output wire [127:0] irq_priority_flat,
    output wire         sysresetreq,
    output wire         sleeponexit,
    output wire         sleepdeep,
    output wire [23:0]  systick_current
);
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
    reg [31:0] actlr_q;
    reg        nmi_pending_q;
    reg        hardfault_pending_q;
    reg        svcall_pending_q;
    reg        pendsv_pending_q;

    wire        nvic_write = write_enable &&
                             (register_offset >= 12'h100) &&
                             (register_offset <= 12'h40F);
    wire        systick_write = write_enable &&
                                (register_offset >= 12'h010) &&
                                (register_offset <= 12'h01F);
    wire [31:0] nvic_read_data;
    wire [31:0] systick_read_data;
    wire [31:0] vect_pending;

    assign vtor = vtor_q;
    assign shpr1 = shpr1_q;
    assign shpr2 = shpr2_q;
    assign shpr3 = shpr3_q;
    assign ccr = ccr_q;
    assign nmi_pending = nmi_pending_q;
    assign hardfault_pending = hardfault_pending_q;
    assign svcall_pending = svcall_pending_q;
    assign pendsv_pending = pendsv_pending_q;
    assign sysresetreq = aircr_q[2];
    assign sleeponexit = scr_q[1];
    assign sleepdeep = scr_q[2];

    // VECTPENDING is informational; exception selection is performed in the
    // core using the complete pending and priority state.
    assign vect_pending = ({23'b0, svcall_pending_q} != 32'b0)
                        ? 32'd11
                        : pendsv_pending_q ? 32'd14
                        : systick_pending ? 32'd15
                        : 32'd0;

    m3_nvic nvic (
        .clk(clk),
        .reset_n(reset_n),
        .irq(irq),
        .write_enable(nvic_write),
        .register_offset(register_offset),
        .write_data(write_data),
        .write_strobes(write_strobes),
        .read_data(nvic_read_data),
        .activate_enable(exception_enter_enable &&
                         (exception_enter_number >= 9'd16)),
        .activate_index(exception_enter_number[3:0]),
        .deactivate_enable(exception_exit_enable &&
                           (exception_exit_number >= 9'd16)),
        .deactivate_index(exception_exit_number[3:0]),
        .enabled_irq(enabled_irq),
        .pending_irq(pending_irq),
        .active_irq(active_irq),
        .priority_flat(irq_priority_flat)
    );

    m3_systick systick (
        .clk(clk),
        .reset_n(reset_n),
        .write_enable(systick_write),
        .register_offset(register_offset[3:0]),
        .write_data(write_data),
        .write_strobes(write_strobes),
        .read_data(systick_read_data),
        .exception_pending(systick_pending),
        .current_value(systick_current)
    );

    always @* begin
        read_data = 32'b0;
        if ((register_offset >= 12'h100) &&
            (register_offset <= 12'h40F)) begin
            read_data = nvic_read_data;
        end else if ((register_offset >= 12'h010) &&
                     (register_offset <= 12'h01F)) begin
            read_data = systick_read_data;
        end else begin
            case (register_offset)
                12'h004: read_data = 32'h0000_0001; // ICTR: one IRQ line
                12'h008: read_data = actlr_q;
                12'hD00: read_data = 32'h410F_C231; // Cortex-M3 CPUID
                12'hD04: read_data = {
                    nmi_pending_q,
                    2'b00,
                    pendsv_pending_q,
                    1'b0,
                    systick_pending,
                    1'b0,
                    1'b0,
                    1'b0,
                    2'b00,
                    vect_pending[8:0],
                    1'b0,
                    2'b00,
                    current_exception
                };
                12'hD08: read_data = vtor_q;
                12'hD0C: read_data = {aircr_q[31:16], 5'b0,
                                      aircr_q[10:8], 3'b0, aircr_q[2], 2'b0};
                12'hD10: read_data = scr_q & 32'h0000_0016;
                12'hD14: read_data = ccr_q;
                12'hD18: read_data = shpr1_q;
                12'hD1C: read_data = shpr2_q;
                12'hD20: read_data = shpr3_q;
                12'hD24: read_data = shcsr_q;
                12'hD28: read_data = cfsr_q;
                12'hD2C: read_data = hfsr_q;
                12'hD34: read_data = mmfar_q;
                12'hD38: read_data = bfar_q;
                12'hD3C: read_data = afsr_q;
                12'hD88: read_data = 32'b0; // CPACR: no coprocessors
                default: read_data = 32'b0;
            endcase
        end
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            vtor_q             <= 32'b0;
            aircr_q            <= 32'b0;
            scr_q              <= 32'b0;
            ccr_q              <= 32'h0000_0200; // STKALIGN reset to eight
            shpr1_q            <= 32'b0;
            shpr2_q            <= 32'b0;
            shpr3_q            <= 32'b0;
            shcsr_q            <= 32'b0;
            cfsr_q             <= 32'b0;
            hfsr_q             <= 32'b0;
            mmfar_q            <= 32'b0;
            bfar_q             <= 32'b0;
            afsr_q             <= 32'b0;
            actlr_q            <= 32'b0;
            nmi_pending_q      <= 1'b0;
            hardfault_pending_q <= 1'b0;
            svcall_pending_q   <= 1'b0;
            pendsv_pending_q   <= 1'b0;
        end else begin
            cfsr_q <= cfsr_q | cfsr_set;
            hfsr_q <= hfsr_q | hfsr_set;

            if (svcall_set)
                svcall_pending_q <= 1'b1;
            if (hardfault_set)
                hardfault_pending_q <= 1'b1;

            if (exception_enter_enable) begin
                if (exception_enter_number == 9'd2)
                    nmi_pending_q <= 1'b0;
                if (exception_enter_number == 9'd11)
                    svcall_pending_q <= 1'b0;
                if (exception_enter_number == 9'd14)
                    pendsv_pending_q <= 1'b0;
                if (exception_enter_number == 9'd3)
                    hardfault_pending_q <= 1'b0;
            end

            if (write_enable && !nvic_write && !systick_write) begin
                case (register_offset)
                    12'h008: begin
                        if (write_strobes[0]) actlr_q[7:0] <= write_data[7:0];
                        if (write_strobes[1]) actlr_q[15:8] <= write_data[15:8];
                        if (write_strobes[2]) actlr_q[23:16] <= write_data[23:16];
                        if (write_strobes[3]) actlr_q[31:24] <= write_data[31:24];
                    end
                    12'hD04: begin
                        if (write_data[31]) nmi_pending_q <= 1'b1;
                        if (write_data[28]) pendsv_pending_q <= 1'b1;
                        if (write_data[27]) pendsv_pending_q <= 1'b0;
                        if (write_data[26]) ; // SysTick pending is timer-owned
                        if (write_data[25]) ; // clearing is unavailable here
                    end
                    12'hD08: begin
                        if (write_strobes[0]) vtor_q[7:0] <= 8'b0;
                        if (write_strobes[1]) vtor_q[15:8] <= write_data[15:8];
                        if (write_strobes[2]) vtor_q[23:16] <= write_data[23:16];
                        if (write_strobes[3]) vtor_q[31:24] <= write_data[31:24];
                    end
                    12'hD0C: begin
                        if (write_data[31:16] == 16'h05FA) begin
                            aircr_q[10:8] <= write_data[10:8];
                            aircr_q[2]    <= write_data[2];
                        end
                    end
                    12'hD10: scb_write_scr(write_data, write_strobes);
                    12'hD14: scb_write_ccr(write_data, write_strobes);
                    12'hD18: scb_write_word(shpr1_q, write_data, write_strobes);
                    12'hD1C: scb_write_word(shpr2_q, write_data, write_strobes);
                    12'hD20: scb_write_word(shpr3_q, write_data, write_strobes);
                    12'hD24: scb_write_word(shcsr_q, write_data, write_strobes);
                    12'hD28: cfsr_q <= cfsr_q & ~write_data; // write one to clear
                    12'hD2C: hfsr_q <= hfsr_q & ~write_data;
                    12'hD34: scb_write_word(mmfar_q, write_data, write_strobes);
                    12'hD38: scb_write_word(bfar_q, write_data, write_strobes);
                    12'hD3C: scb_write_word(afsr_q, write_data, write_strobes);
                    default: begin end
                endcase
            end
        end
    end

    // Helper tasks keep byte-strobe handling consistent for the writable SCB
    // words. Tasks are synthesizable Verilog-2005 procedural code.
    task scb_write_word;
        inout reg [31:0] register_value;
        input [31:0] value;
        input [3:0] strobes;
        begin
            if (strobes[0]) register_value[7:0]   <= value[7:0];
            if (strobes[1]) register_value[15:8]  <= value[15:8];
            if (strobes[2]) register_value[23:16] <= value[23:16];
            if (strobes[3]) register_value[31:24] <= value[31:24];
        end
    endtask

    task scb_write_scr;
        input [31:0] value;
        input [3:0] strobes;
        begin
            if (strobes[0]) begin
                scr_q[1] <= value[1];
                scr_q[2] <= value[2];
                scr_q[4] <= value[4];
            end
        end
    endtask

    task scb_write_ccr;
        input [31:0] value;
        input [3:0] strobes;
        begin
            if (strobes[0]) begin
                ccr_q[1] <= value[1];
                ccr_q[3] <= value[3];
                ccr_q[4] <= value[4];
                ccr_q[8] <= value[8];
                ccr_q[9] <= value[9];
            end
            if (strobes[2]) begin
                ccr_q[16] <= value[16];
                ccr_q[17] <= value[17];
            end
        end
    endtask
endmodule
