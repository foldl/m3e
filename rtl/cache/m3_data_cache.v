`timescale 1ns/1ps

// Direct-mapped, write-through data cache.
//
// Cacheable reads fill one complete line on a miss. Cacheable writes update a
// matching line and are always forwarded to memory, so no dirty-line eviction
// path is required. Device/non-cacheable accesses bypass the storage array.
module m3_data_cache #(
    parameter integer INDEX_BITS = 4,
    parameter integer LINE_WORDS = 4
) (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        cache_enable,
    input  wire        invalidate_all,

    input  wire        cpu_req,
    input  wire [31:0] cpu_addr,
    input  wire        cpu_we,
    input  wire [31:0] cpu_wdata,
    input  wire [3:0]  cpu_wstrb,
    input  wire        cpu_cacheable,
    output reg  [31:0] cpu_rdata,
    output reg         cpu_ready,
    output reg         cpu_error,

    output reg         mem_req,
    output reg  [31:0] mem_addr,
    output reg         mem_we,
    output reg  [31:0] mem_wdata,
    output reg  [3:0]  mem_wstrb,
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
    localparam [2:0] CACHE_WRITE     = 3'd2;
    localparam [2:0] CACHE_FILL      = 3'd3;
    localparam [2:0] CACHE_RESPOND   = 3'd4;
    localparam [2:0] CACHE_FILL_GAP  = 3'd5;

    reg [2:0]  state_q;
    reg [31:0] request_addr_q;
    reg        request_we_q;
    reg [31:0] request_wdata_q;
    reg [3:0]  request_wstrb_q;
    reg [31:0] direct_data_q;
    reg        direct_error_q;
    reg [31:0] fill_base_q;
    reg [31:0] fill_target_q;
    reg [INDEX_BITS-1:0] fill_index_q;
    reg [OFFSET_BITS:0]  fill_word_q;
    reg        fill_discard_beat_q;
    reg        response_direct_q;
    reg        response_write_q;
    reg [INDEX_BITS-1:0] response_index_q;
    reg [OFFSET_BITS:0]  response_word_q;
    reg [31:0] response_data_q;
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
    wire [31:0] request_cache_data =
        data_q[(request_index * LINE_WORDS) + request_word];
    wire [31:0] lookup_line_base = {
        cpu_addr[31:OFFSET_BITS + 2],
        {(OFFSET_BITS + 2){1'b0}}
    };
    wire fill_invalidation_event =
        ((state_q == CACHE_FILL) || (state_q == CACHE_FILL_GAP)) &&
        invalidate_all;
    wire discard_fill_beat =
        fill_discard_beat_q || fill_invalidation_event;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state_q        <= CACHE_IDLE;
            request_addr_q <= 32'b0;
            request_we_q   <= 1'b0;
            request_wdata_q <= 32'b0;
            request_wstrb_q <= 4'b0;
            direct_data_q  <= 32'b0;
            direct_error_q <= 1'b0;
            fill_base_q    <= 32'b0;
            fill_target_q  <= 32'b0;
            fill_index_q   <= {INDEX_BITS{1'b0}};
            fill_word_q    <= {(OFFSET_BITS + 1){1'b0}};
            fill_discard_beat_q <= 1'b0;
            response_direct_q <= 1'b0;
            response_write_q <= 1'b0;
            response_index_q <= {INDEX_BITS{1'b0}};
            response_word_q <= {(OFFSET_BITS + 1){1'b0}};
            response_data_q <= 32'b0;
            response_sent_q <= 1'b0;
            valid_q        <= {NUM_LINES{1'b0}};
            cpu_rdata      <= 32'b0;
            cpu_ready      <= 1'b0;
            cpu_error      <= 1'b0;
            mem_req        <= 1'b0;
            mem_addr       <= 32'b0;
            mem_we         <= 1'b0;
            mem_wdata      <= 32'b0;
            mem_wstrb      <= 4'b0;
            hit_count      <= 32'b0;
            miss_count     <= 32'b0;
        end else begin
            if (state_q != CACHE_RESPOND) begin
                cpu_ready <= 1'b0;
                cpu_error <= 1'b0;
            end
            mem_req   <= 1'b0;
            mem_we    <= 1'b0;
            mem_wstrb <= 4'b0;

            if (invalidate_all)
                valid_q <= {NUM_LINES{1'b0}};
            if (fill_invalidation_event && (state_q == CACHE_FILL))
                fill_discard_beat_q <= 1'b1;

            case (state_q)
                CACHE_IDLE: begin
                    if (cpu_req) begin
                        request_addr_q  <= cpu_addr;
                        request_we_q    <= cpu_we;
                        request_wdata_q <= cpu_wdata;
                        request_wstrb_q <= cpu_wstrb;

                        if (cpu_we) begin
                            if (!cpu_cacheable || !cache_enable)
                                miss_count <= miss_count + 32'd1;
                            else if (request_hit)
                                hit_count <= hit_count + 32'd1;
                            else
                                miss_count <= miss_count + 32'd1;
                            state_q <= CACHE_WRITE;
                        end else if (request_hit) begin
                            hit_count <= hit_count + 32'd1;
                            response_direct_q <= 1'b0;
                            response_write_q <= 1'b0;
                            response_index_q <= request_index;
                            response_word_q <= request_word;
                            response_sent_q <= 1'b0;
                            state_q <= CACHE_RESPOND;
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
                            // Expose no partially filled line. If filling
                            // stops with an error, this index must remain a
                            // miss rather than return mixed old/new words.
                            valid_q[request_index] <= 1'b0;
                            state_q <= CACHE_FILL;
                        end
                    end
                end

                CACHE_DIRECT: begin
                    mem_req   <= 1'b1;
                    mem_addr  <= request_addr_q & 32'hFFFF_FFFC;
                    mem_we    <= request_we_q;
                    mem_wdata <= request_wdata_q;
                    mem_wstrb <= request_we_q ? request_wstrb_q : 4'b0000;
                    if (mem_ready || mem_error) begin
                        direct_data_q  <= mem_rdata;
                        direct_error_q <= mem_error;
                        response_direct_q <= 1'b1;
                        response_write_q <= request_we_q;
                        response_data_q <= mem_rdata;
                        response_sent_q <= 1'b0;
                        mem_req <= 1'b0;
                        mem_we  <= 1'b0;
                        mem_wstrb <= 4'b0;
                        state_q <= CACHE_RESPOND;
                    end
                end

                CACHE_WRITE: begin
                    mem_req   <= 1'b1;
                    mem_addr  <= request_addr_q & 32'hFFFF_FFFC;
                    mem_we    <= 1'b1;
                    mem_wdata <= request_wdata_q;
                    mem_wstrb <= request_wstrb_q;
                    if (mem_ready || mem_error) begin
                        mem_req <= 1'b0;
                        mem_we  <= 1'b0;
                        mem_wstrb <= 4'b0;
                        direct_error_q <= mem_error;
                        response_direct_q <= 1'b1;
                        response_write_q <= 1'b1;
                        response_data_q <= 32'b0;
                        response_sent_q <= 1'b0;
                        if (mem_ready && !mem_error &&
                            cache_enable && cpu_cacheable && request_hit) begin
                            if (request_wstrb_q[0])
                                data_q[(request_index * LINE_WORDS) +
                                       request_word][7:0]
                                    <= request_wdata_q[7:0];
                            if (request_wstrb_q[1])
                                data_q[(request_index * LINE_WORDS) +
                                       request_word][15:8]
                                    <= request_wdata_q[15:8];
                            if (request_wstrb_q[2])
                                data_q[(request_index * LINE_WORDS) +
                                       request_word][23:16]
                                    <= request_wdata_q[23:16];
                            if (request_wstrb_q[3])
                                data_q[(request_index * LINE_WORDS) +
                                       request_word][31:24]
                                    <= request_wdata_q[31:24];
                        end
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
                                response_write_q <= 1'b0;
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
                    // Ensure MEM_REQ goes low for a full cycle between beats.
                    if (fill_invalidation_event)
                        fill_word_q <= {(OFFSET_BITS + 1){1'b0}};
                    state_q <= CACHE_FILL;
                end

                CACHE_RESPOND: begin
                    if (!response_sent_q) begin
                        cpu_error <= direct_error_q;
                        cpu_ready <= !direct_error_q;
                        cpu_rdata <= response_direct_q
                                   ? response_data_q
                                   : data_q[(response_index_q * LINE_WORDS) +
                                            response_word_q];
                        response_sent_q <= 1'b1;
                    end else begin
                        // Hold the response for one cycle, then wait for the
                        // request to drop before starting another transaction.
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

