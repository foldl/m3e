`timescale 1ns/1ps

// Two-way set-associative, read-only instruction cache.
//
// The cache stores 16-byte lines. A cacheable miss requests one complete line
// with the held burst handshake. The line is assembled only after a successful
// burst response, so a failed fill cannot expose partial data. The replacement
// policy is true LRU within each two-way set.
//
// Maintenance operations use MAINT_OP as follows:
//   2'b00: clean (no-op for an instruction cache)
//   2'b01: invalidate
//   2'b10: clean-invalidate
// The requester holds MAINT_REQ until MAINT_READY or MAINT_ERROR.
module m3_instruction_cache #(
    parameter integer INDEX_BITS = 4
) (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        cache_enable,

    input  wire        maint_req,
    input  wire [1:0]  maint_op,
    input  wire        maint_all,
    input  wire [31:0] maint_addr,
    output reg         maint_ready,
    output reg         maint_error,

    input  wire        cpu_req,
    input  wire [31:0] cpu_addr,
    input  wire        cpu_cacheable,
    output reg  [31:0] cpu_rdata,
    output reg         cpu_ready,
    output reg         cpu_error,

    output reg         burst_req,
    output reg  [31:0] burst_addr,
    output reg         burst_we,
    output reg  [3:0]  burst_len,
    output reg  [127:0] burst_wdata,
    output reg  [15:0] burst_wstrb,
    input  wire [127:0] burst_rdata,
    input  wire        burst_ready,
    input  wire        burst_error,

    output reg  [31:0] hit_count,
    output reg  [31:0] miss_count
);
`include "m3_cache_encoding.vh"
`include "m3_cache_geometry.vh"

    localparam [2:0] CACHE_IDLE       = 3'd0;
    localparam [2:0] CACHE_DIRECT     = 3'd1;
    localparam [2:0] CACHE_FILL       = 3'd2;
    localparam [2:0] CACHE_RESPOND    = 3'd3;
    localparam [2:0] CACHE_MAINT      = 3'd4;
    localparam [2:0] CACHE_MAINT_RESP = 3'd5;
    localparam [2:0] CACHE_FILL_WRITE = 3'd6;

    reg [2:0]  state_q;
    reg [31:0] request_addr_q;
    reg [INDEX_BITS-1:0] request_set_q;
    reg [1:0]  request_word_q;

    reg [INDEX_BITS-1:0] fill_set_q;
    reg        fill_way_q;
    reg [TAG_BITS-1:0] fill_tag_q;
    reg [31:0] fill_line_addr_q;
    reg [127:0] fill_data_q;
    reg [1:0]  fill_word_q;

    reg [31:0] response_data_q;
    reg        response_error_q;
    reg        response_sent_q;

    reg [1:0]  maint_op_q;
    reg        maint_all_q;
    reg [31:0] maint_addr_q;
    reg        maint_error_q;
    reg        maint_sent_q;

    (* ram_style = "distributed" *)
    reg [31:0] data_q [0:(TOTAL_LINES * 4)-1];
    reg [TAG_BITS-1:0] tag_q [0:TOTAL_LINES-1];
    reg [TOTAL_LINES-1:0] valid_q;
    reg [NUM_SETS-1:0] lru_q;

    wire [INDEX_BITS-1:0] request_set =
        cpu_addr[INDEX_BITS+3:4];
    wire [1:0] request_word = cpu_addr[3:2];
    wire [TAG_BITS-1:0] request_tag =
        cpu_addr[31:INDEX_BITS+4];
    wire [31:0] request_line_addr = {cpu_addr[31:4], 4'b0000};

    wire request_way0_match =
        valid_q[request_set] &&
        (tag_q[request_set] == request_tag);
    wire request_way1_match =
        valid_q[NUM_SETS + request_set] &&
        (tag_q[NUM_SETS + request_set] == request_tag);
    wire request_hit =
        cache_enable && cpu_cacheable &&
        (request_way0_match || request_way1_match);
    wire request_hit_way = request_way1_match;
    wire request_victim_way =
        !valid_q[request_set] ? 1'b0 :
        !valid_q[NUM_SETS + request_set] ? 1'b1 :
        lru_q[request_set];

    wire [INDEX_BITS-1:0] maint_set =
        maint_addr_q[INDEX_BITS+3:4];
    wire [TAG_BITS-1:0] maint_tag =
        maint_addr_q[31:INDEX_BITS+4];
    wire maint_way0_match =
        valid_q[maint_set] &&
        (tag_q[maint_set] == maint_tag);
    wire maint_way1_match =
        valid_q[NUM_SETS + maint_set] &&
        (tag_q[NUM_SETS + maint_set] == maint_tag);

    // A single full-word write port lets FPGA synthesis infer LUTRAM for the
    // cache data array instead of dissolving it into thousands of flip-flops.
    reg        data_write_enable;
    reg [INDEX_BITS:0] data_write_line;
    reg [1:0]  data_write_word;
    reg [31:0] data_write_data;

    always @* begin
        data_write_enable = 1'b0;
        data_write_line   = {(INDEX_BITS+1){1'b0}};
        data_write_word   = 2'b00;
        data_write_data   = 32'b0;
        if (state_q == CACHE_FILL_WRITE) begin
            data_write_enable = 1'b1;
            data_write_line = fill_way_q * NUM_SETS + fill_set_q;
            data_write_word = fill_word_q;
            data_write_data =
                fill_data_q[(fill_word_q * 32) +: 32];
        end
    end

    always @(posedge clk) begin
        if (data_write_enable)
            data_q[data_write_line * 4 + data_write_word]
                <= data_write_data;
    end

    integer reset_index;
    integer set_index;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state_q           <= CACHE_IDLE;
            request_addr_q    <= 32'b0;
            request_set_q     <= {INDEX_BITS{1'b0}};
            request_word_q    <= 2'b0;
            fill_set_q        <= {INDEX_BITS{1'b0}};
            fill_way_q        <= 1'b0;
            fill_tag_q        <= {TAG_BITS{1'b0}};
            fill_line_addr_q  <= 32'b0;
            fill_data_q       <= 128'b0;
            fill_word_q       <= 2'b00;
            response_data_q   <= 32'b0;
            response_error_q  <= 1'b0;
            response_sent_q   <= 1'b0;
            maint_op_q        <= M3_MAINT_CLEAN;
            maint_all_q       <= 1'b0;
            maint_addr_q      <= 32'b0;
            maint_error_q     <= 1'b0;
            maint_sent_q      <= 1'b0;
            valid_q           <= {TOTAL_LINES{1'b0}};
            for (reset_index = 0; reset_index < TOTAL_LINES;
                 reset_index = reset_index + 1) begin
                tag_q[reset_index] <= {TAG_BITS{1'b0}};
            end
            for (reset_index = 0; reset_index < NUM_SETS;
                 reset_index = reset_index + 1) begin
                lru_q[reset_index] <= 1'b0;
            end
            cpu_rdata        <= 32'b0;
            cpu_ready        <= 1'b0;
            cpu_error        <= 1'b0;
            burst_req        <= 1'b0;
            burst_addr       <= 32'b0;
            burst_we         <= 1'b0;
            burst_len        <= 4'b0;
            burst_wdata      <= 128'b0;
            burst_wstrb      <= 16'b0;
            maint_ready      <= 1'b0;
            maint_error      <= 1'b0;
            hit_count        <= 32'b0;
            miss_count       <= 32'b0;
        end else begin
            burst_req   <= 1'b0;
            burst_we    <= 1'b0;
            burst_len   <= 4'b0;
            burst_wdata <= 128'b0;
            burst_wstrb <= 16'b0;
            maint_ready <= 1'b0;
            maint_error <= 1'b0;

            if (state_q != CACHE_RESPOND) begin
                cpu_ready <= 1'b0;
                cpu_error <= 1'b0;
            end

            case (state_q)
                CACHE_IDLE: begin
                    response_sent_q <= 1'b0;
                    if (maint_req) begin
                        maint_op_q   <= maint_op;
                        maint_all_q  <= maint_all;
                        maint_addr_q <= maint_addr;
                        maint_sent_q <= 1'b0;
                        state_q      <= CACHE_MAINT;
                    end else if (cpu_req) begin
                        request_addr_q <= cpu_addr;
                        request_set_q  <= request_set;
                        request_word_q <= request_word;
                        if (request_hit) begin
                            hit_count <= hit_count + 32'd1;
                            response_data_q <=
                                data_q[((request_hit_way ? NUM_SETS : 0) +
                                        request_set) * 4 + request_word];
                            response_error_q <= 1'b0;
                            lru_q[request_set] <= ~request_hit_way;
                            state_q <= CACHE_RESPOND;
                        end else if (!cache_enable || !cpu_cacheable) begin
                            miss_count <= miss_count + 32'd1;
                            state_q <= CACHE_DIRECT;
                        end else begin
                            miss_count <= miss_count + 32'd1;
                            fill_set_q       <= request_set;
                            fill_way_q       <= request_victim_way;
                            fill_tag_q       <= request_tag;
                            fill_line_addr_q <= request_line_addr;
                            state_q          <= CACHE_FILL;
                        end
                    end
                end

                CACHE_DIRECT: begin
                    burst_addr <= {request_addr_q[31:2], 2'b00};
                    burst_we   <= 1'b0;
                    burst_len  <= 4'd0;
                    if (burst_error) begin
                        response_data_q  <= 32'b0;
                        response_error_q <= 1'b1;
                        state_q <= CACHE_RESPOND;
                    end else if (burst_ready) begin
                        response_data_q  <= burst_rdata[31:0];
                        response_error_q <= 1'b0;
                        state_q <= CACHE_RESPOND;
                    end else begin
                        burst_req <= 1'b1;
                    end
                end

                CACHE_FILL: begin
                    burst_addr <= fill_line_addr_q;
                    burst_we   <= 1'b0;
                    burst_len  <= 4'd3;
                    if (burst_error) begin
                        response_data_q  <= 32'b0;
                        response_error_q <= 1'b1;
                        state_q <= CACHE_RESPOND;
                    end else if (burst_ready) begin
                        fill_data_q <= burst_rdata;
                        fill_word_q <= 2'd0;
                        state_q <= CACHE_FILL_WRITE;
                    end else begin
                        burst_req <= 1'b1;
                    end
                end

                CACHE_FILL_WRITE: begin
                    if (fill_word_q == 2'd3) begin
                        tag_q[fill_way_q * NUM_SETS + fill_set_q] <=
                            fill_tag_q;
                        valid_q[fill_way_q * NUM_SETS + fill_set_q] <= 1'b1;
                        lru_q[fill_set_q] <= ~fill_way_q;
                        case (request_word_q)
                            2'd0: response_data_q <= fill_data_q[31:0];
                            2'd1: response_data_q <= fill_data_q[63:32];
                            2'd2: response_data_q <= fill_data_q[95:64];
                            default:
                                response_data_q <= fill_data_q[127:96];
                        endcase
                        response_error_q <= 1'b0;
                        state_q <= CACHE_RESPOND;
                    end else begin
                        fill_word_q <= fill_word_q + 2'd1;
                    end
                end

                CACHE_RESPOND: begin
                    if (!response_sent_q) begin
                        cpu_rdata <= response_data_q;
                        cpu_error <= response_error_q;
                        cpu_ready <= !response_error_q;
                        response_sent_q <= 1'b1;
                    end else begin
                        cpu_ready <= 1'b0;
                        cpu_error <= 1'b0;
                        if (!cpu_req || (cpu_addr != request_addr_q)) begin
                            response_sent_q <= 1'b0;
                            state_q <= CACHE_IDLE;
                        end
                    end
                end

                CACHE_MAINT: begin
                    maint_error_q <= (maint_op_q == 2'b11);
                    if ((maint_op_q == M3_MAINT_INVALIDATE) ||
                        (maint_op_q == M3_MAINT_CLEAN_INVALIDATE)) begin
                        if (maint_all_q) begin
                            valid_q <= {TOTAL_LINES{1'b0}};
                            for (set_index = 0; set_index < NUM_SETS;
                                 set_index = set_index + 1) begin
                                lru_q[set_index] <= 1'b0;
                            end
                        end else begin
                            if (maint_way0_match)
                                valid_q[maint_set] <= 1'b0;
                            if (maint_way1_match)
                                valid_q[NUM_SETS + maint_set] <= 1'b0;
                            lru_q[maint_set] <= 1'b0;
                        end
                    end
                    state_q <= CACHE_MAINT_RESP;
                end

                CACHE_MAINT_RESP: begin
                    if (!maint_sent_q) begin
                        maint_error <= maint_error_q;
                        maint_ready <= !maint_error_q;
                        maint_sent_q <= 1'b1;
                    end else begin
                        maint_ready <= 1'b0;
                        maint_error <= 1'b0;
                        if (!maint_req) begin
                            maint_sent_q <= 1'b0;
                            state_q <= CACHE_IDLE;
                        end
                    end
                end

                default: begin
                    state_q <= CACHE_IDLE;
                end
            endcase
        end
    end
endmodule
