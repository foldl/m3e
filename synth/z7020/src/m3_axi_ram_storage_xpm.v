`timescale 1ns/1ps

// Xilinx XPM storage backend for m3_axi_dual_port_ram.
//
// Two simple-dual-port banks avoid exposing three physical ports to Vivado:
// one bank serves instruction fetches and the other serves data. Data writes
// are mirrored into the instruction bank so instruction fetches remain
// coherent with writes performed through the data AXI port.
module m3_axi_ram_storage #(
    parameter FIRMWARE_HEX = "firmware.mem",
    parameter integer ADDRESS_WIDTH = 13,
    parameter LOAD_FIRMWARE = 1
) (
    input  wire                     clk,

    input  wire                     i_read_en,
    input  wire                     i_read_valid,
    input  wire [ADDRESS_WIDTH-1:0] i_read_address,
    output wire [31:0]              i_read_data,

    input  wire                     d_read_en,
    input  wire                     d_read_valid,
    input  wire [ADDRESS_WIDTH-1:0] d_read_address,
    output wire [31:0]              d_read_data,

    input  wire                     d_write_en,
    input  wire                     d_write_valid,
    input  wire [ADDRESS_WIDTH-1:0] d_write_address,
    input  wire [31:0]              d_write_data,
    input  wire [3:0]               d_write_strb
);
    localparam integer MEMORY_SIZE = (1 << ADDRESS_WIDTH) * 32;

    wire [31:0] instruction_read_q;
    wire [31:0] data_read_q;
    reg         instruction_read_valid_q;
    reg         data_read_valid_q;

    assign i_read_data = instruction_read_valid_q ? instruction_read_q
                                                  : 32'b0;
    assign d_read_data = data_read_valid_q ? data_read_q : 32'b0;

    always @(posedge clk) begin
        if (i_read_en)
            instruction_read_valid_q <= i_read_valid;
        if (d_read_en)
            data_read_valid_q <= d_read_valid;
    end

    (* XPM_MODULE = "TRUE" *)
    xpm_memory_sdpram #(
        .MEMORY_SIZE(MEMORY_SIZE),
        .MEMORY_PRIMITIVE("block"),
        .CLOCKING_MODE("common_clock"),
        .ECC_MODE("no_ecc"),
        .MEMORY_INIT_FILE(LOAD_FIRMWARE ? FIRMWARE_HEX : "none"),
        .MEMORY_INIT_PARAM(""),
        .USE_MEM_INIT(LOAD_FIRMWARE),
        .WAKEUP_TIME("disable_sleep"),
        .AUTO_SLEEP_TIME(0),
        .MESSAGE_CONTROL(0),
        .USE_EMBEDDED_CONSTRAINT(0),
        .MEMORY_OPTIMIZATION("true"),
        .WRITE_DATA_WIDTH_A(32),
        .BYTE_WRITE_WIDTH_A(8),
        .ADDR_WIDTH_A(ADDRESS_WIDTH),
        .RST_MODE_A("SYNC"),
        .READ_DATA_WIDTH_B(32),
        .ADDR_WIDTH_B(ADDRESS_WIDTH),
        .READ_RESET_VALUE_B("0"),
        .READ_LATENCY_B(1),
        .WRITE_MODE_B("no_change"),
        .RST_MODE_B("SYNC")
    ) instruction_memory (
        .sleep(1'b0),
        .clka(clk),
        .ena(d_write_en && d_write_valid),
        .wea(d_write_strb),
        .addra(d_write_address),
        .dina(d_write_data),
        .injectsbiterra(1'b0),
        .injectdbiterra(1'b0),
        .clkb(clk),
        .rstb(1'b0),
        .enb(i_read_en && i_read_valid),
        .regceb(1'b1),
        .addrb(i_read_address),
        .doutb(instruction_read_q),
        .sbiterrb(),
        .dbiterrb()
    );

    (* XPM_MODULE = "TRUE" *)
    xpm_memory_sdpram #(
        .MEMORY_SIZE(MEMORY_SIZE),
        .MEMORY_PRIMITIVE("block"),
        .CLOCKING_MODE("common_clock"),
        .ECC_MODE("no_ecc"),
        .MEMORY_INIT_FILE(LOAD_FIRMWARE ? FIRMWARE_HEX : "none"),
        .MEMORY_INIT_PARAM(""),
        .USE_MEM_INIT(LOAD_FIRMWARE),
        .WAKEUP_TIME("disable_sleep"),
        .AUTO_SLEEP_TIME(0),
        .MESSAGE_CONTROL(0),
        .USE_EMBEDDED_CONSTRAINT(0),
        .MEMORY_OPTIMIZATION("true"),
        .WRITE_DATA_WIDTH_A(32),
        .BYTE_WRITE_WIDTH_A(8),
        .ADDR_WIDTH_A(ADDRESS_WIDTH),
        .RST_MODE_A("SYNC"),
        .READ_DATA_WIDTH_B(32),
        .ADDR_WIDTH_B(ADDRESS_WIDTH),
        .READ_RESET_VALUE_B("0"),
        .READ_LATENCY_B(1),
        .WRITE_MODE_B("no_change"),
        .RST_MODE_B("SYNC")
    ) data_memory (
        .sleep(1'b0),
        .clka(clk),
        .ena(d_write_en && d_write_valid),
        .wea(d_write_strb),
        .addra(d_write_address),
        .dina(d_write_data),
        .injectsbiterra(1'b0),
        .injectdbiterra(1'b0),
        .clkb(clk),
        .rstb(1'b0),
        .enb(d_read_en && d_read_valid),
        .regceb(1'b1),
        .addrb(d_read_address),
        .doutb(data_read_q),
        .sbiterrb(),
        .dbiterrb()
    );
endmodule
