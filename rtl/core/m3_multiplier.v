`timescale 1ns/1ps

// 32x32 multiply and optional 64-bit accumulate.
//
// The same combinational unit serves MUL, MLA/MLS, and the long multiply
// instructions. For unsigned zero-extension and signed sign-extension, the
// full product is selected before the optional accumulator is applied.
module m3_multiplier (
    input  wire [31:0] operand_a,
    input  wire [31:0] operand_b,
    input  wire        signed_mode,

    input  wire        accumulate,
    input  wire        subtract_accumulator,
    input  wire [31:0] accumulator_low,
    input  wire [31:0] accumulator_high,

    output reg  [31:0] product_low,
    output reg  [31:0] product_high,
    output reg  [63:0] product,
    output reg  [31:0] result_low,
    output reg  [31:0] result_high,
    output reg  [63:0] result
);
    wire signed [63:0] signed_product;
    wire        [63:0] unsigned_product;
    wire        [63:0] accumulator;
    wire        [63:0] selected_product;

    assign signed_product =
        $signed(operand_a) * $signed(operand_b);
    assign unsigned_product = operand_a * operand_b;
    assign selected_product = signed_mode ? signed_product : unsigned_product;
    assign accumulator = {accumulator_high, accumulator_low};

    always @* begin
        product = selected_product;
        product_low = selected_product[31:0];
        product_high = selected_product[63:32];

        result = selected_product;
        if (accumulate) begin
            if (subtract_accumulator)
                result = selected_product - accumulator;
            else
                result = selected_product + accumulator;
        end

        result_low = result[31:0];
        result_high = result[63:32];
    end
endmodule
