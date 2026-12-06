`timescale 1ns/1ps

// Small direct-mapped instruction cache.
//
// Each line contains LINE_WORDS aligned 32-bit words. Cacheable misses fill a
// complete line; non-cacheable requests bypass the storage array. The CPU and
// memory interfaces both use a request-held-until-ready/error handshake.
module m3_instruction_cache #(
    parameter integer INDEX_BITS = 4,
    parameter integer LINE_WORDS = 4
) (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        cache_enable,
    input  wire        invalidate_all,
    input  wire        invalidate_line_valid,
    input  wire [31:0] invalidate_line_address,

    input  wire        cpu_req,
    input  wire [31:0] cpu_addr,
    input  wire        cpu_cacheable,
    output reg  [31:0] cpu_rdata,
    output reg         cpu_ready,
    output reg         cpu_error,

    output reg         mem_req,
    output reg  [31:0] mem_addr,
    input  wire [31:0] mem_rdata,
    input  wire        mem_ready,
    input  wire        mem_error,

    output reg  [31:0] hit_count,
    output reg  [31:0] miss_count
);
    localparam integer NUM_LINES = (1 << INDEX_BITS);
    localparam integer OFFSET_BITS = (LINE_WORDS == 1) ? 0 :
                                     (LINE_WORDS == 2) ? 1 :
                                     (LINE_WORDS == 4) ? 2 :
                                     (LINE_WORDS == 8) ? 3 : 4;

    localparam [2:0] CACHE_IDLE      = 3'd0;
    localparam [2:0] CACHE_DIRECT    = 3'd1;
    localparam [2:0] CACHE_FILL      = 3'd2;
    localparam [2:0] CACHE_RESPOND   = 3'd3;
    localparam [2:0] CACHE_FILL_GAP  = 3'd4;

    reg [2:0]  state_q;
    reg [31:0] request_addr_q;
    reg [31:0] direct_data_q;
    reg        direct_error_q;
    reg [31:0] fill_base_q;
    reg [31:0] fill_target_q;
    reg [INDEX_BITS-1:0] fill_index_q;
    reg [OFFSET_BITS:0]  fill_word_q;
    reg        fill_discard_beat_q;
    reg        response_direct_q;
    reg [INDEX_BITS-1:0] response_index_q;
    reg [OFFSET_BITS:0]  response_word_q;
    reg        response_sent_q;

    reg [31:0] data_q [0:(NUM_LINES * LINE_WORDS)-1];
    reg [31 - INDEX_BITS - OFFSET_BITS - 2:0] tag_q [0:NUM_LINES-1];
    reg [NUM_LINES-1:0] valid_q;

    wire [INDEX_BITS-1:0] request_index =
        cpu_addr[INDEX_BITS + OFFSET_BITS + 1:OFFSET_BITS + 2];
    wire [OFFSET_BITS:0] request_word =
        cpu_addr[OFFSET_BITS + 1:2];
    wire [31 - INDEX_BITS - OFFSET_BITS - 2:0] request_tag =
        cpu_addr[31:INDEX_BITS + OFFSET_BITS + 2];
    wire request_hit =
        cache_enable && cpu_cacheable && valid_q[request_index] &&
        (tag_q[request_index] == request_tag);
    wire [31:0] request_hit_data =
        data_q[(request_index * LINE_WORDS) + request_word];
    wire [31:0] lookup_line_base = {
        cpu_addr[31:OFFSET_BITS + 2],
        {(OFFSET_BITS + 2){1'b0}}
    };

    wire [INDEX_BITS-1:0] invalidate_index =
        invalidate_line_address[INDEX_BITS + OFFSET_BITS + 1:
                                OFFSET_BITS + 2];
    wire fill_invalidation_event =
        ((state_q == CACHE_FILL) || (state_q == CACHE_FILL_GAP)) &&
        (invalidate_all ||
         (invalidate_line_valid && (invalidate_index == fill_index_q)));
    wire discard_fill_beat =
        fill_discard_beat_q || fill_invalidation_event;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state_q        <= CACHE_IDLE;
            request_addr_q <= 32'b0;
            direct_data_q  <= 32'b0;
            direct_error_q <= 1'b0;
            fill_base_q    <= 32'b0;
            fill_target_q  <= 32'b0;
            fill_index_q   <= {INDEX_BITS{1'b0}};
            fill_word_q    <= {(OFFSET_BITS + 1){1'b0}};
            fill_discard_beat_q <= 1'b0;
            response_direct_q <= 1'b0;
            response_index_q <= {INDEX_BITS{1'b0}};
            response_word_q <= {(OFFSET_BITS + 1){1'b0}};
            response_sent_q <= 1'b0;
            valid_q        <= {NUM_LINES{1'b0}};
            cpu_rdata      <= 32'b0;
            cpu_ready      <= 1'b0;
            cpu_error      <= 1'b0;
            mem_req        <= 1'b0;
            mem_addr       <= 32'b0;
            hit_count      <= 32'b0;
            miss_count     <= 32'b0;
        end else begin
            if (state_q != CACHE_RESPOND) begin
                cpu_ready <= 1'b0;
                cpu_error <= 1'b0;
            end
            mem_req   <= 1'b0;

            if (invalidate_all)
                valid_q <= {NUM_LINES{1'b0}};
            if (invalidate_line_valid)
                valid_q[invalidate_index] <= 1'b0;
            if (fill_invalidation_event && (state_q == CACHE_FILL))
                fill_discard_beat_q <= 1'b1;

            case (state_q)
                CACHE_IDLE: begin
                    if (cpu_req) begin
                        request_addr_q <= cpu_addr;
                        if (request_hit) begin
                            hit_count <= hit_count + 32'd1;
                            response_direct_q <= 1'b0;
                            response_index_q <= request_index;
                            response_word_q <= request_word;
                            response_sent_q <= 1'b0;
                            state_q   <= CACHE_RESPOND;
                        end else if (!cache_enable || !cpu_cacheable) begin
                            miss_count <= miss_count + 32'd1;
                            state_q <= CACHE_DIRECT;
                        end else begin
                            miss_count <= miss_count + 32'd1;
                            fill_base_q <= lookup_line_base;
                            fill_target_q <= cpu_addr;
                            fill_index_q <= request_index;
                            fill_word_q <= {(OFFSET_BITS + 1){1'b0}};
                            fill_discard_beat_q <= 1'b0;
                            // A partially fetched line is not usable. Clear
                            // any line previously occupying this index so an
                            // error cannot expose a mixture of old and new
                            // words as a false hit.
                            valid_q[request_index] <= 1'b0;
                            state_q <= CACHE_FILL;
                        end
                    end
                end

                CACHE_DIRECT: begin
                    mem_req  <= 1'b1;
                    mem_addr <= request_addr_q & 32'hFFFF_FFFC;
                    if (mem_ready || mem_error) begin
                        direct_data_q  <= mem_rdata;
                        direct_error_q <= mem_error;
                        response_direct_q <= 1'b1;
                        response_sent_q <= 1'b0;
                        mem_req <= 1'b0;
                        state_q <= CACHE_RESPOND;
                    end
                end

                CACHE_FILL: begin
                    // Hold the memory request until its response arrives.
                    // If invalidation overlaps this beat, discard that
                    // response and restart from word 0.
                    mem_req  <= 1'b1;
                    mem_addr <= fill_base_q + (fill_word_q * 4);
                    if (mem_error) begin
                        direct_error_q <= 1'b1;
                        response_sent_q <= 1'b0;
                        mem_req <= 1'b0;
                        fill_discard_beat_q <= 1'b0;
                        state_q <= CACHE_RESPOND;
                    end else if (mem_ready) begin
                        mem_req <= 1'b0;
                        if (discard_fill_beat) begin
                            fill_word_q <= {(OFFSET_BITS + 1){1'b0}};
                            fill_discard_beat_q <= 1'b0;
                            state_q <= CACHE_FILL_GAP;
                        end else begin
                            data_q[(fill_index_q * LINE_WORDS) + fill_word_q]
                                <= mem_rdata;
                            if (fill_word_q == (LINE_WORDS - 1)) begin
                                tag_q[fill_index_q] <=
                                    fill_base_q[31:INDEX_BITS +
                                                OFFSET_BITS + 2];
                                valid_q[fill_index_q] <= 1'b1;
                                response_direct_q <= 1'b0;
                                response_index_q <= fill_index_q;
                                response_word_q <=
                                    fill_target_q[OFFSET_BITS + 1:2];
                                response_sent_q <= 1'b0;
                                state_q <= CACHE_RESPOND;
                            end else begin
                                fill_word_q <= fill_word_q + 1'b1;
                                state_q <= CACHE_FILL_GAP;
                            end
                        end
                    end
                end

                CACHE_FILL_GAP: begin
                    // Insert one idle cycle so the memory-side request is
                    // observably deasserted between line beats.
                    if (fill_invalidation_event)
                        fill_word_q <= {(OFFSET_BITS + 1){1'b0}};
                    state_q <= CACHE_FILL;
                end

                CACHE_RESPOND: begin
                    if (!response_sent_q) begin
                        cpu_error <= direct_error_q;
                        cpu_ready <= !direct_error_q;
                        cpu_rdata <= response_direct_q
                                   ? direct_data_q
                                   : data_q[(response_index_q * LINE_WORDS) +
                                            response_word_q];
                        response_sent_q <= 1'b1;
                    end else begin
                        // READY is a one-cycle completion event. Wait for the
                        // requester to withdraw REQ before accepting the next
                        // halfword, preventing stale second-halfword reads.
                        cpu_ready      <= 1'b0;
                        cpu_error      <= 1'b0;
                        if (!cpu_req || (cpu_addr != request_addr_q)) begin
                            direct_error_q <= 1'b0;
                            response_sent_q <= 1'b0;
                            state_q <= CACHE_IDLE;
                        end
                    end
                end

                default: state_q <= CACHE_IDLE;
            endcase
        end
    end
endmodule

