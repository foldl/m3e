`timescale 1ns/1ps

// Two-way set-associative data cache with LRU replacement.
//
// Geometry is fixed at 16-byte lines. WRITE_POLICY selects write-back (1) or
// write-through (0) for cacheable accesses. The bus is the shared held-burst
// contract used by the cache subsystem.
//
// Maintenance operations use MAINT_OP as follows:
//   2'b00: clean
//   2'b01: invalidate (discard, without writeback)
//   2'b10: clean-invalidate
// A maintenance request can target one matching line or all lines. The
// requester holds MAINT_REQ until MAINT_READY or MAINT_ERROR.
module m3_data_cache #(
    parameter integer INDEX_BITS = 4
) (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        cache_enable,
    input  wire        write_policy,

    input  wire        maint_req,
    input  wire [1:0]  maint_op,
    input  wire        maint_all,
    input  wire [31:0] maint_addr,
    output reg         maint_ready,
    output reg         maint_error,

    input  wire        cpu_req,
    input  wire [31:0] cpu_addr,
    input  wire        cpu_we,
    input  wire [31:0] cpu_wdata,
    input  wire [3:0]  cpu_wstrb,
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
    localparam integer NUM_SETS    = (1 << INDEX_BITS);
    localparam integer TOTAL_LINES = (NUM_SETS * 2);
    localparam integer TAG_BITS    = (28 - INDEX_BITS);

    localparam [1:0] MAINT_CLEAN            = 2'b00;
    localparam [1:0] MAINT_INVALIDATE       = 2'b01;
    localparam [1:0] MAINT_CLEAN_INVALIDATE = 2'b10;

    localparam [3:0] CACHE_IDLE        = 4'd0;
    localparam [3:0] CACHE_DIRECT      = 4'd1;
    localparam [3:0] CACHE_EVICT       = 4'd2;
    localparam [3:0] CACHE_FILL        = 4'd3;
    localparam [3:0] CACHE_RESPOND     = 4'd4;
    localparam [3:0] CACHE_MAINT_SETUP = 4'd5;
    localparam [3:0] CACHE_MAINT_SCAN  = 4'd6;
    localparam [3:0] CACHE_MAINT_WB    = 4'd7;
    localparam [3:0] CACHE_MAINT_DONE  = 4'd8;
    localparam [3:0] CACHE_MAINT_RESP  = 4'd9;

    reg [3:0]  state_q;
    reg [31:0] request_addr_q;
    reg [31:0] request_wdata_q;
    reg [3:0]  request_wstrb_q;
    reg        request_we_q;
    reg        request_cacheable_q;
    reg        request_write_policy_q;
    reg [INDEX_BITS-1:0] request_set_q;
    reg [1:0]  request_word_q;
    reg        request_hit_q;
    reg        request_hit_way_q;

    reg [INDEX_BITS-1:0] fill_set_q;
    reg [1:0]  fill_way_q;
    reg [TAG_BITS-1:0] fill_tag_q;
    reg [31:0] fill_line_addr_q;

    reg [31:0] response_data_q;
    reg        response_error_q;
    reg        response_sent_q;

    reg [1:0]  maint_op_q;
    reg        maint_all_q;
    reg [31:0] maint_addr_q;
    reg [31:0] maint_line_addr_q;
    reg [INDEX_BITS-1:0] maint_set_q;
    reg [TAG_BITS-1:0] maint_tag_q;
    reg        maint_error_q;
    reg        maint_sent_q;
    integer    maint_scan_line_q;

    reg [31:0] data_q [0:(TOTAL_LINES * 4)-1];
    reg [TAG_BITS-1:0] tag_q [0:TOTAL_LINES-1];
    reg [TOTAL_LINES-1:0] valid_q;
    reg [TOTAL_LINES-1:0] dirty_q;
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

    wire maint_line_in_target_set =
        (maint_scan_line_q[INDEX_BITS-1:0] == maint_set_q);
    wire maint_line_matches =
        maint_all_q ||
        (valid_q[maint_scan_line_q] && maint_line_in_target_set &&
         (tag_q[maint_scan_line_q] == maint_tag_q));

    integer reset_index;
    integer set_index;
    integer word_index;
    integer scan_line;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state_q                <= CACHE_IDLE;
            request_addr_q         <= 32'b0;
            request_wdata_q        <= 32'b0;
            request_wstrb_q        <= 4'b0;
            request_we_q           <= 1'b0;
            request_cacheable_q    <= 1'b0;
            request_write_policy_q <= 1'b0;
            request_set_q          <= {INDEX_BITS{1'b0}};
            request_word_q         <= 2'b0;
            request_hit_q          <= 1'b0;
            request_hit_way_q      <= 1'b0;
            fill_set_q             <= {INDEX_BITS{1'b0}};
            fill_way_q             <= 1'b0;
            fill_tag_q             <= {TAG_BITS{1'b0}};
            fill_line_addr_q       <= 32'b0;
            response_data_q        <= 32'b0;
            response_error_q       <= 1'b0;
            response_sent_q        <= 1'b0;
            maint_op_q             <= MAINT_CLEAN;
            maint_all_q            <= 1'b0;
            maint_addr_q           <= 32'b0;
            maint_line_addr_q      <= 32'b0;
            maint_set_q            <= {INDEX_BITS{1'b0}};
            maint_tag_q            <= {TAG_BITS{1'b0}};
            maint_error_q          <= 1'b0;
            maint_sent_q           <= 1'b0;
            maint_scan_line_q      <= 0;
            valid_q                <= {TOTAL_LINES{1'b0}};
            dirty_q                <= {TOTAL_LINES{1'b0}};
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
                        state_q <= CACHE_MAINT_SETUP;
                    end else if (cpu_req) begin
                        request_addr_q         <= cpu_addr;
                        request_wdata_q        <= cpu_wdata;
                        request_wstrb_q        <= cpu_wstrb;
                        request_we_q           <= cpu_we;
                        request_cacheable_q    <= cpu_cacheable;
                        request_write_policy_q <= write_policy;
                        request_set_q          <= request_set;
                        request_word_q         <= request_word;
                        request_hit_q          <= request_hit;
                        request_hit_way_q      <= request_hit_way;

                        if (cpu_we) begin
                            if (request_hit) begin
                                hit_count <= hit_count + 32'd1;
                                lru_q[request_set] <= ~request_hit_way;
                                response_data_q <= 32'b0;
                                response_error_q <= 1'b0;
                                if (write_policy) begin
                                    // A write-back write hit changes the dirty
                                    // line without any bus transaction.
                                    if (cpu_wstrb[0])
                                        data_q[((request_hit_way ? NUM_SETS : 0) +
                                                request_set) * 4 +
                                               request_word][7:0]
                                            <= cpu_wdata[7:0];
                                    if (cpu_wstrb[1])
                                        data_q[((request_hit_way ? NUM_SETS : 0) +
                                                request_set) * 4 +
                                               request_word][15:8]
                                            <= cpu_wdata[15:8];
                                    if (cpu_wstrb[2])
                                        data_q[((request_hit_way ? NUM_SETS : 0) +
                                                request_set) * 4 +
                                               request_word][23:16]
                                            <= cpu_wdata[23:16];
                                    if (cpu_wstrb[3])
                                        data_q[((request_hit_way ? NUM_SETS : 0) +
                                                request_set) * 4 +
                                               request_word][31:24]
                                            <= cpu_wdata[31:24];
                                    dirty_q[(request_hit_way ? NUM_SETS : 0) +
                                            request_set] <= 1'b1;
                                    state_q <= CACHE_RESPOND;
                                end else begin
                                    // Write-through hits go to memory first.
                                    state_q <= CACHE_DIRECT;
                                end
                            end else if (cpu_cacheable && cache_enable &&
                                         write_policy) begin
                                miss_count <= miss_count + 32'd1;
                                fill_set_q       <= request_set;
                                fill_way_q       <= request_victim_way;
                                fill_tag_q       <= request_tag;
                                fill_line_addr_q <= request_line_addr;
                                if (dirty_q[request_victim_way * NUM_SETS +
                                            request_set])
                                    state_q <= CACHE_EVICT;
                                else
                                    state_q <= CACHE_FILL;
                            end else begin
                                // Write-through misses and non-cacheable
                                // writes bypass without allocating.
                                miss_count <= miss_count + 32'd1;
                                state_q <= CACHE_DIRECT;
                            end
                        end else if (request_hit) begin
                            hit_count <= hit_count + 32'd1;
                            response_data_q <=
                                data_q[((request_hit_way ? NUM_SETS : 0) +
                                        request_set) * 4 + request_word];
                            response_error_q <= 1'b0;
                            lru_q[request_set] <= ~request_hit_way;
                            state_q <= CACHE_RESPOND;
                        end else if (cpu_cacheable && cache_enable) begin
                            miss_count <= miss_count + 32'd1;
                            fill_set_q       <= request_set;
                            fill_way_q       <= request_victim_way;
                            fill_tag_q       <= request_tag;
                            fill_line_addr_q <= request_line_addr;
                            if (dirty_q[request_victim_way * NUM_SETS +
                                        request_set])
                                state_q <= CACHE_EVICT;
                            else
                                state_q <= CACHE_FILL;
                        end else begin
                            miss_count <= miss_count + 32'd1;
                            state_q <= CACHE_DIRECT;
                        end
                    end
                end

                CACHE_DIRECT: begin
                    burst_addr  <= {request_addr_q[31:2], 2'b00};
                    burst_we    <= request_we_q;
                    burst_len   <= 4'd0;
                    burst_wdata <= {96'b0, request_wdata_q};
                    burst_wstrb <= request_we_q ?
                                   {12'b0, request_wstrb_q} : 16'b0;
                    if (burst_error) begin
                        response_data_q  <= 32'b0;
                        response_error_q <= 1'b1;
                        state_q <= CACHE_RESPOND;
                    end else if (burst_ready) begin
                        if (request_we_q && request_hit_q &&
                            request_cacheable_q) begin
                            if (request_wstrb_q[0])
                                data_q[((request_hit_way_q ? NUM_SETS : 0) +
                                        request_set_q) * 4 +
                                       request_word_q][7:0]
                                    <= request_wdata_q[7:0];
                            if (request_wstrb_q[1])
                                data_q[((request_hit_way_q ? NUM_SETS : 0) +
                                        request_set_q) * 4 +
                                       request_word_q][15:8]
                                    <= request_wdata_q[15:8];
                            if (request_wstrb_q[2])
                                data_q[((request_hit_way_q ? NUM_SETS : 0) +
                                        request_set_q) * 4 +
                                       request_word_q][23:16]
                                    <= request_wdata_q[23:16];
                            if (request_wstrb_q[3])
                                data_q[((request_hit_way_q ? NUM_SETS : 0) +
                                        request_set_q) * 4 +
                                       request_word_q][31:24]
                                    <= request_wdata_q[31:24];
                            lru_q[request_set_q] <=
                                ~request_hit_way_q;
                        end
                        response_data_q <= request_we_q ?
                                           32'b0 : burst_rdata[31:0];
                        response_error_q <= 1'b0;
                        state_q <= CACHE_RESPOND;
                    end else begin
                        burst_req <= 1'b1;
                    end
                end

                CACHE_EVICT: begin
                    burst_addr  <= {
                        tag_q[fill_way_q * NUM_SETS + fill_set_q],
                        fill_set_q,
                        4'b0000
                    };
                    burst_we    <= 1'b1;
                    burst_len   <= 4'd3;
                    burst_wdata <= {
                        data_q[(fill_way_q * NUM_SETS + fill_set_q) * 4 + 3],
                        data_q[(fill_way_q * NUM_SETS + fill_set_q) * 4 + 2],
                        data_q[(fill_way_q * NUM_SETS + fill_set_q) * 4 + 1],
                        data_q[(fill_way_q * NUM_SETS + fill_set_q) * 4 + 0]
                    };
                    burst_wstrb <= 16'hFFFF;
                    if (burst_error) begin
                        // The victim remains valid and dirty; an eviction
                        // failure must not lose its contents.
                        response_data_q  <= 32'b0;
                        response_error_q <= 1'b1;
                        state_q <= CACHE_RESPOND;
                    end else if (burst_ready) begin
                        dirty_q[fill_way_q * NUM_SETS + fill_set_q] <= 1'b0;
                        state_q <= CACHE_FILL;
                    end else begin
                        burst_req <= 1'b1;
                    end
                end

                CACHE_FILL: begin
                    burst_addr <= fill_line_addr_q;
                    burst_we   <= 1'b0;
                    burst_len  <= 4'd3;
                    if (burst_error) begin
                        // The old victim remains coherent. A partially
                        // returned burst is never installed.
                        response_data_q  <= 32'b0;
                        response_error_q <= 1'b1;
                        state_q <= CACHE_RESPOND;
                    end else if (burst_ready) begin
                        for (word_index = 0; word_index < 4;
                             word_index = word_index + 1) begin
                            data_q[(fill_way_q * NUM_SETS + fill_set_q) * 4 +
                                   word_index] <=
                                burst_rdata[(word_index * 32) +: 32];
                        end
                        if (request_we_q && request_cacheable_q &&
                            request_write_policy_q) begin
                            if (request_wstrb_q[0])
                                data_q[(fill_way_q * NUM_SETS + fill_set_q) * 4 +
                                       request_word_q][7:0]
                                    <= request_wdata_q[7:0];
                            if (request_wstrb_q[1])
                                data_q[(fill_way_q * NUM_SETS + fill_set_q) * 4 +
                                       request_word_q][15:8]
                                    <= request_wdata_q[15:8];
                            if (request_wstrb_q[2])
                                data_q[(fill_way_q * NUM_SETS + fill_set_q) * 4 +
                                       request_word_q][23:16]
                                    <= request_wdata_q[23:16];
                            if (request_wstrb_q[3])
                                data_q[(fill_way_q * NUM_SETS + fill_set_q) * 4 +
                                       request_word_q][31:24]
                                    <= request_wdata_q[31:24];
                        end
                        tag_q[fill_way_q * NUM_SETS + fill_set_q] <=
                            fill_tag_q;
                        valid_q[fill_way_q * NUM_SETS + fill_set_q] <= 1'b1;
                        dirty_q[fill_way_q * NUM_SETS + fill_set_q] <=
                            request_we_q && request_cacheable_q &&
                            request_write_policy_q;
                        lru_q[fill_set_q] <= ~fill_way_q;
                        case (request_word_q)
                            2'd0: response_data_q <= burst_rdata[31:0];
                            2'd1: response_data_q <= burst_rdata[63:32];
                            2'd2: response_data_q <= burst_rdata[95:64];
                            default:
                                response_data_q <= burst_rdata[127:96];
                        endcase
                        response_error_q <= 1'b0;
                        state_q <= CACHE_RESPOND;
                    end else begin
                        burst_req <= 1'b1;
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

                CACHE_MAINT_SETUP: begin
                    maint_op_q        <= maint_op;
                    maint_all_q       <= maint_all;
                    maint_addr_q      <= maint_addr;
                    maint_set_q       <= maint_addr[INDEX_BITS+3:4];
                    maint_tag_q       <= maint_addr[31:INDEX_BITS+4];
                    maint_scan_line_q <= 0;
                    maint_error_q     <= 1'b0;
                    maint_sent_q      <= 1'b0;
                    if (maint_op == MAINT_INVALIDATE) begin
                        if (maint_all) begin
                            valid_q <= {TOTAL_LINES{1'b0}};
                            dirty_q <= {TOTAL_LINES{1'b0}};
                            for (set_index = 0; set_index < NUM_SETS;
                                 set_index = set_index + 1) begin
                                lru_q[set_index] <= 1'b0;
                            end
                        end else begin
                            for (scan_line = 0; scan_line < TOTAL_LINES;
                                 scan_line = scan_line + 1) begin
                                if (valid_q[scan_line] &&
                                    (scan_line[INDEX_BITS-1:0] ==
                                     maint_addr[INDEX_BITS+3:4]) &&
                                    (tag_q[scan_line] ==
                                     maint_addr[31:INDEX_BITS+4])) begin
                                    valid_q[scan_line] <= 1'b0;
                                    dirty_q[scan_line] <= 1'b0;
                                end
                            end
                            lru_q[maint_addr[INDEX_BITS+3:4]] <= 1'b0;
                        end
                        state_q <= CACHE_MAINT_DONE;
                    end else if (maint_op == MAINT_CLEAN ||
                                 maint_op == MAINT_CLEAN_INVALIDATE) begin
                        state_q <= CACHE_MAINT_SCAN;
                    end else begin
                        maint_error_q <= 1'b1;
                        state_q <= CACHE_MAINT_DONE;
                    end
                end

                CACHE_MAINT_SCAN: begin
                    if (maint_scan_line_q >= TOTAL_LINES) begin
                        state_q <= CACHE_MAINT_DONE;
                    end else if (maint_line_matches &&
                                 dirty_q[maint_scan_line_q]) begin
                        maint_line_addr_q <= {
                            tag_q[maint_scan_line_q],
                            maint_scan_line_q[INDEX_BITS-1:0],
                            4'b0000
                        };
                        state_q <= CACHE_MAINT_WB;
                    end else begin
                        maint_scan_line_q <= maint_scan_line_q + 1;
                    end
                end

                CACHE_MAINT_WB: begin
                    burst_addr  <= maint_line_addr_q;
                    burst_we    <= 1'b1;
                    burst_len   <= 4'd3;
                    burst_wdata <= {
                        data_q[maint_scan_line_q * 4 + 3],
                        data_q[maint_scan_line_q * 4 + 2],
                        data_q[maint_scan_line_q * 4 + 1],
                        data_q[maint_scan_line_q * 4 + 0]
                    };
                    burst_wstrb <= 16'hFFFF;
                    if (burst_error) begin
                        // Keep the line dirty and valid on failure.
                        maint_error_q <= 1'b1;
                        state_q <= CACHE_MAINT_DONE;
                    end else if (burst_ready) begin
                        dirty_q[maint_scan_line_q] <= 1'b0;
                        maint_scan_line_q <= maint_scan_line_q + 1;
                        state_q <= CACHE_MAINT_SCAN;
                    end else begin
                        burst_req <= 1'b1;
                    end
                end

                CACHE_MAINT_DONE: begin
                    if (!maint_error_q &&
                        (maint_op_q == MAINT_CLEAN_INVALIDATE)) begin
                        if (maint_all_q) begin
                            valid_q <= {TOTAL_LINES{1'b0}};
                            dirty_q <= {TOTAL_LINES{1'b0}};
                            for (set_index = 0; set_index < NUM_SETS;
                                 set_index = set_index + 1) begin
                                lru_q[set_index] <= 1'b0;
                            end
                        end else begin
                            for (scan_line = 0; scan_line < TOTAL_LINES;
                                 scan_line = scan_line + 1) begin
                                if (valid_q[scan_line] &&
                                    (scan_line[INDEX_BITS-1:0] ==
                                     maint_set_q) &&
                                    (tag_q[scan_line] == maint_tag_q)) begin
                                    valid_q[scan_line] <= 1'b0;
                                    dirty_q[scan_line] <= 1'b0;
                                end
                            end
                            lru_q[maint_set_q] <= 1'b0;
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
