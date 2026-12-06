`timescale 1ns/1ps

// Iterative signed/unsigned 32-bit divider.
//
// Division takes 32 active cycles. Results are captured from the final
// iteration so `done` and the result outputs are valid together for one cycle.
// Division by zero returns quotient zero and the original numerator as the
// remainder. Signed INT_MIN / -1 has the architecturally representable result
// INT_MIN and raises `signed_overflow` for the fault/status logic.
module m3_divider (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        start,
    input  wire        signed_mode,
    input  wire [31:0] numerator,
    input  wire [31:0] denominator,

    output reg         busy,
    output reg         done,
    output reg  [31:0] quotient,
    output reg  [31:0] remainder,
    output reg         divide_by_zero,
    output reg         signed_overflow
);
    reg        active_signed_q;
    reg [31:0] numerator_latched_q;
    reg [31:0] divisor_q;
    reg [31:0] running_dividend_q;
    reg [31:0] running_quotient_q;
    reg [31:0] running_remainder_q;
    reg [5:0]  cycles_remaining_q;

    reg        negative_quotient_q;
    reg        negative_remainder_q;

    wire [31:0] numerator_magnitude;
    wire [31:0] denominator_magnitude;
    wire [32:0] shifted_remainder;
    wire        subtract_remainder;
    wire [31:0] remainder_after_subtract;
    wire [31:0] next_remainder;
    wire [31:0] next_quotient;
    wire [31:0] signed_quotient_next;
    wire [31:0] signed_remainder_next;

    assign numerator_magnitude = numerator[31]
                               ? (~numerator + 32'd1)
                               : numerator;
    assign denominator_magnitude = denominator[31]
                                 ? (~denominator + 32'd1)
                                 : denominator;

    assign shifted_remainder =
        {1'b0, running_remainder_q[31:0], running_dividend_q[31]};
    assign subtract_remainder =
        (shifted_remainder >= {1'b0, divisor_q});
    assign remainder_after_subtract =
        shifted_remainder[31:0] - divisor_q;
    assign next_remainder = subtract_remainder
                          ? remainder_after_subtract
                          : shifted_remainder[31:0];
    assign next_quotient =
        {running_quotient_q[30:0], subtract_remainder};
    assign signed_quotient_next = negative_quotient_q
                                ? (~next_quotient + 32'd1)
                                : next_quotient;
    assign signed_remainder_next = negative_remainder_q
                                 ? (~next_remainder + 32'd1)
                                 : next_remainder;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            busy                   <= 1'b0;
            done                   <= 1'b0;
            quotient               <= 32'b0;
            remainder              <= 32'b0;
            divide_by_zero         <= 1'b0;
            signed_overflow        <= 1'b0;
            active_signed_q        <= 1'b0;
            numerator_latched_q    <= 32'b0;
            divisor_q              <= 32'b0;
            running_dividend_q     <= 32'b0;
            running_quotient_q     <= 32'b0;
            running_remainder_q    <= 32'b0;
            cycles_remaining_q     <= 6'b0;
            negative_quotient_q    <= 1'b0;
            negative_remainder_q   <= 1'b0;
        end else begin
            done <= 1'b0;

            if (!busy) begin
                if (start) begin
                    active_signed_q <= signed_mode;
                    numerator_latched_q <= numerator;
                    negative_quotient_q <= signed_mode &&
                                           (numerator[31] ^ denominator[31]);
                    negative_remainder_q <= signed_mode && numerator[31];
                    signed_overflow <= signed_mode &&
                                       (numerator == 32'h8000_0000) &&
                                       (denominator == 32'hFFFF_FFFF);
                    divide_by_zero <= (denominator == 32'b0);

                    if (denominator == 32'b0) begin
                        busy <= 1'b0;
                        done <= 1'b1;
                        quotient <= 32'b0;
                        remainder <= numerator;
                        running_dividend_q <= 32'b0;
                        running_quotient_q <= 32'b0;
                        running_remainder_q <= 32'b0;
                        divisor_q <= 32'b0;
                        cycles_remaining_q <= 6'b0;
                    end else begin
                        busy <= 1'b1;
                        quotient <= 32'b0;
                        remainder <= 32'b0;
                        divisor_q <= signed_mode
                                   ? denominator_magnitude
                                   : denominator;
                        running_dividend_q <= signed_mode
                                            ? numerator_magnitude
                                            : numerator;
                        running_quotient_q <= 32'b0;
                        running_remainder_q <= 32'b0;
                        cycles_remaining_q <= 6'd32;
                    end
                end
            end else begin
                running_dividend_q <=
                    {running_dividend_q[30:0], 1'b0};
                running_remainder_q <= next_remainder;
                running_quotient_q <= next_quotient;
                cycles_remaining_q <= cycles_remaining_q - 6'd1;

                if (cycles_remaining_q == 6'd1) begin
                    busy <= 1'b0;
                    done <= 1'b1;
                    quotient <= active_signed_q
                              ? signed_quotient_next
                              : next_quotient;
                    remainder <= active_signed_q
                               ? signed_remainder_next
                               : next_remainder;
                end
            end
        end
    end
endmodule
