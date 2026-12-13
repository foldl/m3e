`timescale 1ns/1ps

// Single outstanding data transaction controller.
//
// The controller converts a byte, halfword, or word access into stable bus
// write strobes and holds the transaction until the memory responds. Accesses
// that cross a word boundary are split into two word-lane transactions while
// preserving the single start/busy/done interface seen by the core.
module m3_bus_controller (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        start,
    input  wire [31:0] address,
    input  wire        write_enable,
    input  wire [31:0] write_data,
    input  wire [1:0]  access_size,

    output wire        busy,
    output reg         done,
    output reg         error,
    output reg  [31:0] read_data,

    output reg         bus_req,
    output reg         bus_we,
    output reg  [31:0] bus_addr,
    output reg  [31:0] bus_wdata,
    output reg  [3:0]  bus_wstrb,
    input  wire [31:0] bus_rdata,
    input  wire        bus_ready,
    input  wire        bus_error
);
    reg active_q;
    reg phase_q;
    reg split_q;
    reg [1:0] word_offset_q;
    reg [1:0] access_size_q;
    reg write_enable_q;
    reg [31:0] write_data_q;
    reg [31:0] first_read_q;
    reg [31:0] split_read_data_comb;

    assign busy = active_q;

    function [2:0] access_byte_count;
        input [1:0] size;
        begin
            case (size)
                2'd0: access_byte_count = 3'd1;
                2'd1: access_byte_count = 3'd2;
                default: access_byte_count = 3'd4;
            endcase
        end
    endfunction

    function [2:0] first_transaction_bytes;
        input [1:0] size;
        input [1:0] offset;
        reg [2:0] total_bytes;
        reg [2:0] remaining_bytes;
        begin
            total_bytes = access_byte_count(size);
            remaining_bytes = 3'd4 - {1'b0, offset};
            first_transaction_bytes = (total_bytes < remaining_bytes)
                                    ? total_bytes : remaining_bytes;
        end
    endfunction

    function [3:0] lane_mask;
        input [1:0] offset;
        input [2:0] count;
        reg [3:0] contiguous_mask;
        begin
            case (count)
                3'd0: contiguous_mask = 4'b0000;
                3'd1: contiguous_mask = 4'b0001;
                3'd2: contiguous_mask = 4'b0011;
                3'd3: contiguous_mask = 4'b0111;
                default: contiguous_mask = 4'b1111;
            endcase
            lane_mask = contiguous_mask << offset;
        end
    endfunction

    function access_crosses_word;
        input [1:0] size;
        input [1:0] offset;
        begin
            access_crosses_word =
                ({1'b0, offset} + access_byte_count(size)) > 3'd4;
        end
    endfunction

    // Rebase the two aligned words so the requested byte sequence starts at
    // bit zero. Only offsets one through three require a split load.
    always @* begin
        case (word_offset_q)
            2'd1: split_read_data_comb = {bus_rdata[7:0],
                                          first_read_q[31:8]};
            2'd2: split_read_data_comb = {bus_rdata[15:0],
                                          first_read_q[31:16]};
            2'd3: split_read_data_comb = {bus_rdata[23:0],
                                          first_read_q[31:24]};
            default: split_read_data_comb = bus_rdata;
        endcase
    end

    // While active, the captured request attributes are driven from the
    // transaction registers rather than the caller's potentially changed
    // pipeline signals.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            active_q       <= 1'b0;
            done           <= 1'b0;
            error          <= 1'b0;
            read_data      <= 32'b0;
            bus_req        <= 1'b0;
            bus_addr       <= 32'b0;
            bus_we         <= 1'b0;
            bus_wdata      <= 32'b0;
            bus_wstrb      <= 4'b0;
            phase_q        <= 1'b0;
            split_q        <= 1'b0;
            word_offset_q  <= 2'b0;
            access_size_q  <= 2'b0;
            write_enable_q <= 1'b0;
            write_data_q   <= 32'b0;
            first_read_q   <= 32'b0;
        end else begin
            done  <= 1'b0;
            error <= 1'b0;

            if (!active_q) begin
                bus_req <= 1'b0;
                if (start) begin
                    active_q       <= 1'b1;
                    bus_req        <= 1'b1;
                    // Strobes are word lanes. Present the containing aligned
                    // word address so subword stores do not shift their lane
                    // twice in a byte-addressable memory.
                    bus_addr       <= {address[31:2], 2'b00};
                    bus_we         <= write_enable;
                    access_size_q  <= access_size;
                    write_enable_q <= write_enable;
                    write_data_q   <= write_data;
                    word_offset_q  <= address[1:0];
                    phase_q        <= 1'b0;
                    split_q        <= access_crosses_word(access_size,
                                                          address[1:0]);
                    if (write_enable) begin
                        bus_wstrb <= lane_mask(
                            address[1:0],
                            first_transaction_bytes(access_size,
                                                    address[1:0]));
                        bus_wdata <= write_data << (address[1:0] * 8);
                    end else begin
                        bus_wstrb <= 4'b0000;
                        bus_wdata <= 32'b0;
                    end
                end
            end else begin
                if (bus_ready) begin
                    if (split_q && !phase_q) begin
                        first_read_q <= bus_rdata;
                        phase_q      <= 1'b1;
                        bus_addr     <= bus_addr + 32'd4;
                        if (write_enable_q) begin
                            bus_wstrb <= lane_mask(
                                2'b00,
                                access_byte_count(access_size_q) -
                                first_transaction_bytes(access_size_q,
                                                        word_offset_q));
                            bus_wdata <= write_data_q >>
                                         ((4 - word_offset_q) * 8);
                        end else begin
                            bus_wstrb <= 4'b0000;
                            bus_wdata <= 32'b0;
                        end
                    end else begin
                        active_q <= 1'b0;
                        bus_req  <= 1'b0;
                        done     <= 1'b1;
                        if (split_q && !write_enable_q)
                            read_data <= split_read_data_comb;
                        else
                            read_data <= bus_rdata;
                    end
                end else if (bus_error) begin
                    active_q <= 1'b0;
                    bus_req  <= 1'b0;
                    error    <= 1'b1;
                end
            end
        end
    end
endmodule

