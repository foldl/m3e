`timescale 1ns/1ps

module tb_m3_w25q64_ahb;
    localparam [31:0] XIP_BASE = 32'h0001_0000;

    reg         clk;
    reg         reset_n;

    reg  [31:0] i_haddr;
    reg  [2:0]  i_hsize;
    reg  [1:0]  i_htrans;
    reg         i_hwrite;
    reg  [3:0]  i_hprot;
    reg  [31:0] i_hwdata;
    reg  [3:0]  i_hstrb;
    wire        i_hreadyout;
    wire        i_hresp;
    wire [31:0] i_hrdata;

    reg  [31:0] d_haddr;
    reg  [2:0]  d_hsize;
    reg  [1:0]  d_htrans;
    reg         d_hwrite;
    reg  [3:0]  d_hprot;
    reg  [31:0] d_hwdata;
    reg  [3:0]  d_hstrb;
    wire        d_hreadyout;
    wire        d_hresp;
    wire [31:0] d_hrdata;

    wire        spi_sclk;
    wire        spi_cs_n;
    wire [3:0]  spi_io_out;
    wire [3:0]  spi_io_oe;
    wire [3:0]  spi_io;

    reg         erase_req;
    reg  [2:0]  erase_command;
    reg  [23:0] erase_address;
    reg         id_req;
    reg         quad_enable_req;
    reg         error_clear;
    reg         cache_invalidate;
    reg         xip_dual_mode;
    wire        flash_busy;
    wire        flash_error;
    wire [7:0]  flash_status_sr1;
    wire [31:0] flash_jedec_id;
    wire        flash_quad_enabled;
    wire        flash_changed;
    wire        bus_owned;

    integer failures;

    assign spi_io[0] = spi_io_oe[0] ? spi_io_out[0] :
                       model_dual_oe ? model_io[0] :
                       model_quad_oe ? model_io[0] : 1'bz;
    assign spi_io[1] = spi_io_oe[1] ? spi_io_out[1] :
                       model_dual_oe ? model_io[1] :
                       model_quad_oe ? model_io[1] :
                       model_miso_oe ? model_miso[7] : 1'bz;
    assign spi_io[2] = spi_io_oe[2] ? spi_io_out[2] :
                       model_quad_oe ? model_io[2] : 1'bz;
    assign spi_io[3] = spi_io_oe[3] ? spi_io_out[3] :
                       model_quad_oe ? model_io[3] : 1'bz;
    pullup (spi_io[0]);
    pullup (spi_io[1]);
    pullup (spi_io[2]);
    pullup (spi_io[3]);

    m3_w25q64_ahb dut (
        .clk(clk),
        .reset_n(reset_n),

        .i_s_ahb_haddr(i_haddr),
        .i_s_ahb_hsize(i_hsize),
        .i_s_ahb_htrans(i_htrans),
        .i_s_ahb_hwrite(i_hwrite),
        .i_s_ahb_hprot(i_hprot),
        .i_s_ahb_hwdata(i_hwdata),
        .i_s_ahb_hstrb(i_hstrb),
        .i_s_ahb_hready(1'b1),
        .i_s_ahb_hreadyout(i_hreadyout),
        .i_s_ahb_hresp(i_hresp),
        .i_s_ahb_hrdata(i_hrdata),

        .d_s_ahb_haddr(d_haddr),
        .d_s_ahb_hsize(d_hsize),
        .d_s_ahb_htrans(d_htrans),
        .d_s_ahb_hwrite(d_hwrite),
        .d_s_ahb_hprot(d_hprot),
        .d_s_ahb_hwdata(d_hwdata),
        .d_s_ahb_hstrb(d_hstrb),
        .d_s_ahb_hready(1'b1),
        .d_s_ahb_hreadyout(d_hreadyout),
        .d_s_ahb_hresp(d_hresp),
        .d_s_ahb_hrdata(d_hrdata),

        .spi_sclk(spi_sclk),
        .spi_cs_n(spi_cs_n),
        .spi_io_out(spi_io_out),
        .spi_io_oe(spi_io_oe),
        .spi_io_in(spi_io),

        .indirect_busy(1'b0),
        .erase_req(erase_req),
        .erase_command(erase_command),
        .erase_address(erase_address),
        .id_req(id_req),
        .quad_enable_req(quad_enable_req),
        .wren_only_req(1'b0),
        .reset_only_req(1'b0),
        .error_clear(error_clear),
        .flash_busy(flash_busy),
        .flash_error(flash_error),
        .flash_status_sr1(flash_status_sr1),
        .flash_jedec_id(flash_jedec_id),
        .flash_quad_enabled(flash_quad_enabled),
        .flash_changed(flash_changed),
        .bus_owned(bus_owned),
        .cache_invalidate(cache_invalidate),
        .xip_dual_mode(xip_dual_mode)
    );

    // Small behavioral W25Q64 subset: 03h, 02h, 06h, 05h, 35h, 01h, 9Fh,
    // and sector erase.
    reg [7:0]  flash_mem [0:65535];
    reg [3:0]  spi_bit_count;
    reg [7:0]  spi_rx_shift;
    reg [7:0]  model_miso;
    reg        model_miso_oe;
    reg [3:0]  model_io;
    reg        model_quad_oe;
    reg        model_dual_oe;
    reg [1:0]  model_dual_pair;
    reg [3:0]  model_state;
    reg [7:0]  model_opcode;
    reg [7:0]  last_requested_opcode;
    reg [23:0] model_address;
    reg [1:0]  model_address_bytes;
    reg [1:0]  model_id_bytes;
    reg        model_wel;
    reg        model_qe;
    reg        model_status_two_byte;
    reg        model_quad_high_nibble;
    reg        model_continuous;
    reg [31:0] model_quad_rx_shift;
    reg [15:0] model_busy_count;
    integer    model_program_index;
    integer    model_init_index;
    integer    flash_changed_count;

    localparam [3:0] MODEL_COMMAND = 4'd0;
    localparam [3:0] MODEL_ADDRESS = 4'd1;
    localparam [3:0] MODEL_DATA    = 4'd2;
    localparam [3:0] MODEL_STATUS  = 4'd3;
    localparam [3:0] MODEL_DUMMY   = 4'd4;
    localparam [3:0] MODEL_QUAD    = 4'd5;
    localparam [3:0] MODEL_STATUS_WRITE = 4'd6;
    localparam [3:0] MODEL_QUAD_PROGRAM = 4'd7;
    localparam [3:0] MODEL_SINGLE_READ = 4'd8;
    localparam [3:0] MODEL_QUAD_ADDRESS = 4'd9;
    localparam [3:0] MODEL_DUAL = 4'd10;

    always @(posedge clk) begin
        if (flash_changed)
            flash_changed_count <= flash_changed_count + 1;
        if (model_busy_count != 0) begin
            model_busy_count <= model_busy_count - 1;
            if (model_busy_count == 1)
                model_wel <= 1'b0;
        end
    end

    always @(posedge spi_sclk or posedge spi_cs_n) begin
        if (spi_cs_n) begin
            spi_bit_count <= 4'd0;
            spi_rx_shift  <= 8'd0;
        end else begin
`ifdef W25Q64_PIN_DEBUG
            $display("SPI rise state=%0d bit=%0d oe=%b model_oe=%b miso=%02h io0=%b",
                     model_state, spi_bit_count, spi_io_oe[0],
                     model_miso_oe, model_miso, spi_io[0]);
`endif
            if ((model_state == MODEL_QUAD_PROGRAM) ||
                (model_state == MODEL_QUAD_ADDRESS)) begin
                spi_rx_shift <= {
                    spi_rx_shift[3:0],
                    spi_io[3], spi_io[2], spi_io[1], spi_io[0]
                };
                if (model_state == MODEL_QUAD_ADDRESS)
                    model_quad_rx_shift <= {
                        model_quad_rx_shift[27:0],
                        spi_io[3], spi_io[2], spi_io[1], spi_io[0]
                    };
            end else
                spi_rx_shift <= {spi_rx_shift[6:0], spi_io[0]};
            spi_bit_count <= spi_bit_count + 4'd1;
        end
    end

    always @(negedge spi_sclk or posedge spi_cs_n) begin
        if (spi_cs_n) begin
            model_state     <= model_continuous ?
                               MODEL_QUAD_ADDRESS : MODEL_COMMAND;
            model_miso_oe   <= 1'b0;
            model_quad_oe   <= 1'b0;
            model_dual_oe   <= 1'b0;
            model_dual_pair <= 2'd0;
            if (!model_continuous)
                model_opcode <= 8'h00;
            model_address   <= 24'h000000;
            model_address_bytes <= 2'd0;
            model_id_bytes  <= 2'd0;
            model_program_index <= 0;
            model_status_two_byte <= 1'b0;
            model_quad_rx_shift <= 32'b0;
        end else begin
            if (model_state == MODEL_DUAL) begin
                if (model_dual_pair == 2'd3) begin
                    model_program_index <= model_program_index + 1;
                    model_dual_pair <= 2'd0;
                    model_io[1:0] <= {
                        flash_mem[model_address[15:0] +
                                  model_program_index + 1][7:6]
                    };
                end else begin
                    model_dual_pair <= model_dual_pair + 2'd1;
                    case (model_dual_pair)
                        2'd0: model_io[1:0] <= {
                            flash_mem[model_address[15:0] +
                                      model_program_index][5:4]
                        };
                        2'd1: model_io[1:0] <= {
                            flash_mem[model_address[15:0] +
                                      model_program_index][3:2]
                        };
                        default: model_io[1:0] <= {
                            flash_mem[model_address[15:0] +
                                      model_program_index][1:0]
                        };
                    endcase
                end
            end else if (model_state == MODEL_QUAD_PROGRAM) begin
                if (model_quad_high_nibble) begin
                    model_quad_high_nibble <= 1'b0;
                end else begin
                    flash_mem[model_address[15:0] +
                              model_program_index] <= spi_rx_shift;
                    model_program_index <= model_program_index + 1;
                    model_quad_high_nibble <= 1'b1;
                    if (model_program_index == 255)
                        model_busy_count <= 16'd80;
                end
            end else if (model_state == MODEL_QUAD) begin
                if (model_quad_high_nibble) begin
                    model_io <= {
                        flash_mem[model_address[15:0] +
                                  model_program_index][3:0]
                    };
                    model_quad_high_nibble <= 1'b0;
                end else begin
                    model_program_index <= model_program_index + 1;
                    model_io <= {
                        flash_mem[model_address[15:0] +
                                  model_program_index + 1][7:4]
                    };
                    model_quad_high_nibble <= 1'b1;
                end
            end else if (model_state == MODEL_SINGLE_READ) begin
                if (spi_bit_count == 4'd8) begin
                    spi_bit_count <= 4'd0;
                    model_program_index <= model_program_index + 1;
                    model_miso <= flash_mem[
                        model_address[15:0] + model_program_index + 1
                    ];
                end
            end else if ((model_state == MODEL_DUMMY) &&
                         (model_opcode == 8'hEB) &&
                         (spi_bit_count == 4'd4)) begin
                spi_bit_count <= 4'd0;
                model_state <= MODEL_QUAD;
                model_quad_oe <= 1'b1;
                model_quad_high_nibble <= 1'b1;
                model_program_index <= 0;
                model_io <= flash_mem[model_address[15:0]][7:4];
            end else if (spi_bit_count == 4'd8) begin
                spi_bit_count <= 4'd0;

                case (model_state)
                    MODEL_COMMAND: begin
                        model_opcode <= spi_rx_shift;
                        last_requested_opcode <= spi_rx_shift;
                        case (spi_rx_shift)
                            8'hEB: begin
                                model_state <= MODEL_QUAD_ADDRESS;
                                model_quad_rx_shift <= 32'b0;
                                model_miso_oe <= 1'b0;
                                model_quad_oe <= 1'b0;
                            end
                            8'h03, 8'h3B, 8'h32, 8'h02, 8'h20, 8'h52, 8'hD8: begin
                                model_state <= MODEL_ADDRESS;
                                model_address_bytes <= 2'd0;
                                model_miso_oe <= 1'b0;
                            end
                            8'h06: begin
                                model_wel <= 1'b1;
                                model_miso_oe <= 1'b0;
                            end
                            8'h05: begin
                                model_state <= MODEL_STATUS;
                                model_miso_oe <= 1'b1;
                                model_miso <= {6'b0, model_wel, 1'b0};
                            end
                            8'h35: begin
                                model_state <= MODEL_STATUS;
                                model_miso_oe <= 1'b1;
                                model_miso <= {6'b0, model_qe, 1'b0};
                            end
                            8'h01: begin
                                model_state <= MODEL_STATUS_WRITE;
                                model_status_two_byte <= 1'b0;
                                model_miso_oe <= 1'b0;
                            end
                            8'h9F: begin
                                model_state <= MODEL_STATUS;
                                model_miso_oe <= 1'b1;
                                model_miso <= 8'hEF;
                                model_id_bytes <= 2'd0;
                            end
                            8'hC7: begin
                                for (model_init_index = 0;
                                     model_init_index < 65536;
                                     model_init_index = model_init_index + 1)
                                    flash_mem[model_init_index] <= 8'hFF;
                                model_busy_count <= 16'd128;
                                model_miso_oe <= 1'b0;
                            end
                            default: model_miso_oe <= 1'b0;
                        endcase
                    end

                    MODEL_QUAD_ADDRESS: begin
                        model_address <= model_quad_rx_shift[31:8];
                        model_continuous <=
                            (model_quad_rx_shift[5:4] == 2'b10);
                        model_program_index <= 0;
                        model_state <= MODEL_DUMMY;
                        model_miso_oe <= 1'b0;
                        model_quad_oe <= 1'b0;
                    end

                    MODEL_ADDRESS: begin
                        model_address <= {model_address[15:0],
                                          spi_rx_shift};
                        if (model_address_bytes == 2'd2) begin
                            if (model_opcode == 8'h03) begin
                                model_state <= MODEL_SINGLE_READ;
                                model_miso_oe <= 1'b1;
                                model_quad_oe <= 1'b0;
                                model_program_index <= 0;
                                model_miso <=
                                    flash_mem[
                                        {model_address[15:0],
                                         spi_rx_shift}
                                    ];
                            end else if (model_opcode == 8'h3B) begin
                                model_state <= MODEL_DUMMY;
                                model_miso_oe <= 1'b0;
                                model_quad_oe <= 1'b0;
                                model_dual_oe <= 1'b0;
                                model_program_index <= 0;
                            end else if (model_opcode == 8'h32) begin
                                model_state <= MODEL_QUAD_PROGRAM;
                                model_quad_oe <= 1'b0;
                                model_quad_high_nibble <= 1'b1;
                                model_program_index <= 0;
                            end else if (model_opcode == 8'h02) begin
                                model_state <= MODEL_DATA;
                                model_quad_oe <= 1'b0;
                                model_program_index <= 0;
                            end else begin
                                for (model_init_index = 0;
                                     model_init_index < 4096;
                                     model_init_index = model_init_index + 1)
                                    flash_mem[(model_address & 16'hF000) +
                                              model_init_index] <= 8'hFF;
                                model_busy_count <= 16'd128;
                                model_miso_oe <= 1'b0;
                            end
                        end else begin
                            model_address_bytes <= model_address_bytes + 2'd1;
                        end
                    end

                    MODEL_DATA: begin
                        flash_mem[model_address[15:0] +
                                  model_program_index] <= spi_rx_shift;
                        model_program_index <= model_program_index + 1;
                        if (model_program_index == 255) begin
                            model_busy_count <= 16'd80;
                        end
                    end

                    MODEL_DUMMY: begin
                        if (model_opcode == 8'h3B) begin
                            if (spi_io_oe[3:2] !== 2'b11) begin
                                $display(
                                    "FAIL: 3Bh data phase did not hold IO2/IO3 high"
                                );
                                failures = failures + 1;
                            end
                            model_state <= MODEL_DUAL;
                            model_dual_oe <= 1'b1;
                            model_dual_pair <= 2'd0;
                            model_io[1:0] <= {
                                flash_mem[model_address[15:0]][7:6]
                            };
                        end else begin
                            model_state <= MODEL_QUAD;
                            model_quad_oe <= 1'b1;
                            model_quad_high_nibble <= 1'b1;
                            model_io <= {
                                flash_mem[model_address[15:0]][7:4]
                            };
                        end
                    end

                    MODEL_STATUS_WRITE: begin
                        if (model_status_two_byte) begin
                            model_qe <= spi_rx_shift[1];
                            model_busy_count <= 16'd64;
                            model_state <= MODEL_COMMAND;
                        end else begin
                            model_status_two_byte <= 1'b1;
                        end
                    end

                    MODEL_STATUS: begin
                        if (model_opcode == 8'h05) begin
                            model_miso <= {6'b0, model_wel, 1'b0};
                        end else if (model_opcode == 8'h9F) begin
                            case (model_id_bytes)
                                2'd0: begin
                                    model_miso <= 8'h40;
                                    model_id_bytes <= 2'd1;
                                end
                                2'd1: begin
                                    model_miso <= 8'h17;
                                    model_id_bytes <= 2'd2;
                                end
                                default: begin
                                    model_miso <= 8'h17;
                                end
                            endcase
                        end
                    end
                endcase
            end

            if (model_state != MODEL_QUAD) begin
                if ((spi_bit_count != 4'd8) && model_miso_oe)
                    model_miso <= {model_miso[6:0], 1'b0};
            end
        end
    end

    always #5 clk = ~clk;

    task fail;
        input [8*96-1:0] message;
        begin
            $display("FAIL: %0s", message);
            failures = failures + 1;
        end
    endtask

    task ahb_read;
        input         use_instruction;
        input  [31:0] address;
        output [31:0] value;
        output        error;
        integer timeout;
        begin
            @(negedge clk);
            if (use_instruction) begin
                i_haddr  = address;
                i_hsize  = 3'b010;
                i_htrans = 2'b10;
                i_hwrite = 1'b0;
                i_hstrb  = 4'b0000;
            end else begin
                d_haddr  = address;
                d_hsize  = 3'b010;
                d_htrans = 2'b10;
                d_hwrite = 1'b0;
                d_hstrb  = 4'b0000;
            end
            @(posedge clk);
            @(negedge clk);
            if (use_instruction) i_htrans = 2'b00;
            else                d_htrans = 2'b00;

            timeout = 0;
            while (timeout < 80000) begin
                #1;
                if (use_instruction ? i_hreadyout : d_hreadyout)
                    timeout = 80000;
                else begin
                    @(posedge clk);
                    timeout = timeout + 1;
                end
            end
            value = use_instruction ? i_hrdata : d_hrdata;
            error = use_instruction ? i_hresp : d_hresp;
            if ((timeout >= 80000) &&
                !(use_instruction ? i_hreadyout : d_hreadyout))
                fail("AHB read timeout");
            @(posedge clk);
        end
    endtask

    task ahb_read_instruction_checked;
        input  [31:0] address;
        input  [31:0] expected;
        reg    [31:0] got;
        reg           err;
        integer       timeout;
        begin
            @(negedge clk);
            i_haddr  = address;
            i_hsize  = 3'b010;
            i_htrans = 2'b10;
            i_hwrite = 1'b0;
            i_hstrb  = 4'b0000;
            @(posedge clk);
            @(negedge clk);
            i_htrans = 2'b00;
            timeout = 0;
            while ((timeout < 80000) && !i_hreadyout) begin
                @(posedge clk);
                #1;
                timeout = timeout + 1;
            end
            if (!i_hreadyout)
                fail("concurrent instruction read timeout");
            got = i_hrdata;
            err = i_hresp;
            if (err || (got !== expected)) begin
                $display("INFO: concurrent I addr=%08h got=%08h exp=%08h err=%b",
                         address, got, expected, err);
                fail("concurrent instruction read mismatch");
            end
            @(posedge clk);
        end
    endtask

    task ahb_read_data_checked;
        input  [31:0] address;
        input  [31:0] expected;
        reg    [31:0] got;
        reg           err;
        integer       timeout;
        begin
            @(negedge clk);
            d_haddr  = address;
            d_hsize  = 3'b010;
            d_htrans = 2'b10;
            d_hwrite = 1'b0;
            d_hstrb  = 4'b0000;
            @(posedge clk);
            @(negedge clk);
            d_htrans = 2'b00;
            timeout = 0;
            while ((timeout < 80000) && !d_hreadyout) begin
                @(posedge clk);
                #1;
                timeout = timeout + 1;
            end
            if (!d_hreadyout)
                fail("concurrent data read timeout");
            got = d_hrdata;
            err = d_hresp;
            if (err || (got !== expected)) begin
                $display("INFO: concurrent D addr=%08h got=%08h exp=%08h err=%b",
                         address, got, expected, err);
                fail("concurrent data read mismatch");
            end
            @(posedge clk);
        end
    endtask

    function [31:0] stress_word;
        input [7:0]  seed;
        input [15:0] offset;
        reg   [7:0]  byte0;
        reg   [7:0]  byte1;
        reg   [7:0]  byte2;
        reg   [7:0]  byte3;
        begin
            byte0 = ((offset + 16'd0) * 8'd7) ^ seed;
            byte1 = ((offset + 16'd1) * 8'd7) ^ seed;
            byte2 = ((offset + 16'd2) * 8'd7) ^ seed;
            byte3 = ((offset + 16'd3) * 8'd7) ^ seed;
            stress_word = {byte3, byte2, byte1, byte0};
        end
    endfunction

    task ahb_write;
        input  [31:0] address;
        input  [31:0] value;
        input  [3:0]  strobes;
        output        error;
        integer timeout;
        begin
            @(negedge clk);
            d_haddr  = address;
            d_hsize  = 3'b010;
            d_htrans = 2'b10;
            d_hwrite = 1'b1;
            d_hwdata = value;
            d_hstrb  = strobes;
            @(posedge clk);
            @(negedge clk);
            d_htrans = 2'b00;

            timeout = 0;
            while (timeout < 80000) begin
                #1;
                if (d_hreadyout)
                    timeout = 80000;
                else begin
                    @(posedge clk);
                    timeout = timeout + 1;
                end
            end
            error = d_hresp;
            if ((timeout >= 80000) && !d_hreadyout)
                fail("AHB write timeout");
            @(posedge clk);
        end
    endtask

    task wait_flash_idle;
        integer timeout;
        begin
            timeout = 0;
            while (flash_busy && timeout < 30000) begin
                @(posedge clk);
                timeout = timeout + 1;
            end
            if (timeout >= 30000)
                fail("flash command timeout");
        end
    endtask

    reg [31:0] value;
    reg        error;
    reg [31:0] old_changed_count;
    integer    timeout;
    integer    stress_i;
    integer    stress_d;

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        i_haddr = 32'b0;
        i_hsize = 3'b010;
        i_htrans = 2'b00;
        i_hwrite = 1'b0;
        i_hprot = 4'b0010;
        i_hwdata = 32'b0;
        i_hstrb = 4'b0;
        d_haddr = 32'b0;
        d_hsize = 3'b010;
        d_htrans = 2'b00;
        d_hwrite = 1'b0;
        d_hprot = 4'b0011;
        d_hwdata = 32'b0;
        d_hstrb = 4'b0;
        erase_req = 1'b0;
        erase_command = 3'b0;
        erase_address = 24'b0;
        id_req = 1'b0;
        quad_enable_req = 1'b0;
        error_clear = 1'b0;
        cache_invalidate = 1'b0;
        xip_dual_mode = 1'b1;
        failures = 0;
        old_changed_count = 32'b0;
        flash_changed_count = 0;
        model_qe = 1'b0;
        model_continuous = 1'b0;
        model_quad_rx_shift = 32'b0;
        last_requested_opcode = 8'h00;

        for (model_init_index = 0; model_init_index < 65536;
             model_init_index = model_init_index + 1)
            flash_mem[model_init_index] = 8'hFF;
        flash_mem[16'h0000] <= 8'h44;
        flash_mem[16'h0001] <= 8'h33;
        flash_mem[16'h0002] <= 8'h22;
        flash_mem[16'h0003] <= 8'h11;
        flash_mem[16'h0004] <= 8'h88;
        flash_mem[16'h0005] <= 8'h77;
        flash_mem[16'h0006] <= 8'h66;
        flash_mem[16'h0007] <= 8'h55;
        flash_mem[16'h0080] <= 8'h0B;
        flash_mem[16'h0081] <= 8'h48;
        flash_mem[16'h0082] <= 8'h0C;
        flash_mem[16'h0083] <= 8'h49;
        flash_mem[16'h0084] <= 8'h0C;
        flash_mem[16'h0085] <= 8'h4A;
        flash_mem[16'h0086] <= 8'h91;
        flash_mem[16'h0087] <= 8'h42;
        flash_mem[16'h0088] <= 8'h04;
        flash_mem[16'h0089] <= 8'hD2;
        flash_mem[16'h008A] <= 8'h50;
        flash_mem[16'h008B] <= 8'hF8;
        flash_mem[16'h008C] <= 8'h04;
        flash_mem[16'h008D] <= 8'h3B;
        flash_mem[16'h008E] <= 8'h41;
        flash_mem[16'h008F] <= 8'hF8;
        for (model_init_index = 0; model_init_index < 16;
             model_init_index = model_init_index + 1)
            flash_mem[16'h0400 + model_init_index] <=
                8'h40 + model_init_index * 3;
        for (model_init_index = 0; model_init_index < 1024;
             model_init_index = model_init_index + 1) begin
            flash_mem[16'h6000 + model_init_index] <=
                (model_init_index * 7) ^ 8'hA5;
            flash_mem[16'h8000 + model_init_index] <=
                (model_init_index * 7) ^ 8'h3C;
        end
        flash_mem[16'hFFFC] <= 8'hEF;
        flash_mem[16'hFFFD] <= 8'hBE;
        flash_mem[16'hFFFE] <= 8'hAD;
        flash_mem[16'hFFFF] <= 8'hDE;

        repeat (4) @(posedge clk);
        reset_n = 1'b1;
        repeat (2) @(posedge clk);

        @(negedge clk);
        id_req = 1'b1;
        @(posedge clk);
        @(negedge clk);
        id_req = 1'b0;
        wait_flash_idle;
        if (flash_jedec_id !== 32'h00EF4017) begin
            $display("INFO: JEDEC=%08h", flash_jedec_id);
            fail("JEDEC ID mismatch");
        end

        @(negedge clk);
        quad_enable_req = 1'b1;
        @(posedge clk);
        @(negedge clk);
        quad_enable_req = 1'b0;
        wait_flash_idle;
        if (!flash_quad_enabled)
            fail("quad enable sequence did not set QE");

        // An instruction line fill is served by the dedicated 3Bh reader.
        ahb_read(1'b1, XIP_BASE + 32'h0, value, error);
        if (last_requested_opcode !== 8'h3B)
            fail("XIP line fill did not use the 3Bh read opcode");
        if (error || (value !== 32'h11223344)) begin
            $display("INFO: instruction word0=%08h error=%b", value, error);
            fail("instruction line word 0 mismatch");
        end

        // A processor reset is independent of the board-level reset. Its
        // cache_invalidate pulse must discard the cached instruction line.
        last_requested_opcode = 8'h00;
        @(negedge clk);
        cache_invalidate = 1'b1;
        @(posedge clk);
        @(negedge clk);
        cache_invalidate = 1'b0;
        ahb_read(1'b1, XIP_BASE + 32'h0, value, error);
        if (error || (value !== 32'h11223344))
            fail("instruction line refill after invalidation mismatch");
        if (last_requested_opcode !== 8'h3B)
            fail("processor reset did not invalidate the XIP line cache");

        ahb_read(1'b1, XIP_BASE + 32'h4, value, error);
        if (error || (value !== 32'h55667788)) begin
            $display("INFO: instruction word1=%08h error=%b", value, error);
            fail("instruction line word 1 mismatch");
        end
        ahb_read(1'b1, XIP_BASE + 32'h8, value, error);
        if (error || (value !== 32'hFFFFFFFF)) begin
            $display("INFO: instruction word2=%08h error=%b", value, error);
            fail("instruction line word 2 mismatch");
        end
        ahb_read(1'b1, XIP_BASE + 32'h80, value, error);
        if (error || (value !== 32'h490C480B)) begin
            $display("INFO: instruction word 0x80=%08h error=%b",
                     value, error);
            fail("instruction line at 0x80 mismatch");
        end
        ahb_read(1'b1, XIP_BASE + 32'h84, value, error);
        if (error || (value !== 32'h42914A0C)) begin
            $display("INFO: instruction word 0x84=%08h error=%b",
                     value, error);
            fail("instruction line at 0x84 mismatch");
        end
        ahb_read(1'b1, XIP_BASE + 32'h88, value, error);
        if (error || (value !== 32'hF850D204)) begin
            $display("INFO: instruction word 0x88=%08h error=%b",
                     value, error);
            fail("instruction line at 0x88 mismatch");
        end
        ahb_read(1'b1, XIP_BASE + 32'h8C, value, error);
        if (error || (value !== 32'hF8413B04)) begin
            $display("INFO: instruction word 0x8C=%08h error=%b",
                     value, error);
            fail("instruction line at 0x8C mismatch");
        end
        ahb_read(1'b0, XIP_BASE + 32'h400, value, error);
        if (error || (value !== 32'h49464340)) begin
            $display("INFO: data word 0x400=%08h error=%b",
                     value, error);
            fail("data line at 0x400 mismatch");
        end

        // A data line fill selected in one cycle must keep its address even
        // when an instruction request arrives while line_reader_start is
        // asserted. This is the cache-bypass case: the instruction port is
        // continuously requesting words while string literals come through
        // the data port.
        @(negedge clk);
        cache_invalidate = 1'b1;
        @(posedge clk);
        @(negedge clk);
        cache_invalidate = 1'b0;

        d_haddr  = XIP_BASE + 32'h400;
        d_hsize  = 3'b010;
        d_htrans = 2'b10;
        d_hwrite = 1'b0;
        d_hstrb  = 4'b0000;
        i_htrans = 2'b00;
        @(posedge clk);
        @(negedge clk);
        d_htrans = 2'b00;
        i_haddr  = XIP_BASE;
        i_hsize  = 3'b010;
        i_htrans = 2'b10;
        i_hwrite = 1'b0;
        i_hstrb  = 4'b0000;
        @(posedge clk);
        @(negedge clk);
        i_htrans = 2'b00;

        timeout = 0;
        while (!d_hreadyout && (timeout < 80000)) begin
            @(posedge clk);
            #1;
            timeout = timeout + 1;
        end
        if (!d_hreadyout)
            fail("concurrent data line fill timeout");
        if (d_hresp || (d_hrdata !== 32'h49464340)) begin
            $display("INFO: concurrent data word=%08h error=%b",
                     d_hrdata, d_hresp);
            fail("instruction start cycle corrupted data line");
        end

        timeout = 0;
        while (!i_hreadyout && (timeout < 80000)) begin
            @(posedge clk);
            #1;
            timeout = timeout + 1;
        end
        if (!i_hreadyout)
            fail("concurrent instruction line fill timeout");
        if (i_hresp || (i_hrdata !== 32'h11223344)) begin
            $display("INFO: concurrent instruction word=%08h error=%b",
                     i_hrdata, i_hresp);
            fail("instruction line after data fill mismatch");
        end
        @(posedge clk);

        // Run independent instruction and data miss streams at the same time.
        // Each iteration moves to a new 16-byte line, so the engine must
        // arbitrate their line fills continuously.
        fork
            begin : stress_instruction_stream
                for (stress_i = 0; stress_i < 48;
                     stress_i = stress_i + 1) begin
                    repeat (stress_i & 3) @(posedge clk);
                    ahb_read_instruction_checked(
                        XIP_BASE + 32'h6000 + (stress_i * 16),
                        stress_word(8'hA5, stress_i * 16)
                    );
                end
            end
            begin : stress_data_stream
                for (stress_d = 0; stress_d < 48;
                     stress_d = stress_d + 1) begin
                    repeat (stress_d & 1) @(posedge clk);
                    ahb_read_data_checked(
                        XIP_BASE + 32'h8000 + (stress_d * 16),
                        stress_word(8'h3C, stress_d * 16)
                    );
                end
            end
        join

        // Select the single-lane 03h reader at runtime and force a refill.
        @(negedge clk);
        xip_dual_mode = 1'b0;
        cache_invalidate = 1'b1;
        @(posedge clk);
        @(negedge clk);
        cache_invalidate = 1'b0;
        last_requested_opcode = 8'h00;
        ahb_read(1'b1, XIP_BASE + 32'h0, value, error);
        if (last_requested_opcode !== 8'h03)
            fail("runtime single mode did not use the 03h read opcode");
        if (error || (value !== 32'h11223344)) begin
            $display("INFO: single-mode instruction word0=%08h error=%b",
                     value, error);
            fail("runtime single-mode instruction line mismatch");
        end

        // Restore the default dual-output mode and verify another refill.
        @(negedge clk);
        xip_dual_mode = 1'b1;
        cache_invalidate = 1'b1;
        @(posedge clk);
        @(negedge clk);
        cache_invalidate = 1'b0;
        last_requested_opcode = 8'h00;
        ahb_read(1'b1, XIP_BASE + 32'h0, value, error);
        if (last_requested_opcode !== 8'h3B)
            fail("runtime dual mode did not restore the 3Bh read opcode");
        if (error || (value !== 32'h11223344))
            fail("runtime dual-mode instruction line mismatch");

        // A DAP page-program sequence may follow a bootloader data read of
        // the same XIP line. The cached line must not absorb the writes.
        ahb_read(1'b0, XIP_BASE + 32'h0, value, error);
        if (error || (value !== 32'h11223344))
            fail("data line at 0 for write-after-read test mismatch");

        // Stage one complete 256-byte page, which is committed by a single
        // Page Program frame.
        old_changed_count = flash_changed_count;
        for (timeout = 0; timeout < 64; timeout = timeout + 1) begin
            ahb_write(XIP_BASE + (timeout * 4),
                      32'hA5C3_0000 + timeout, 4'hF, error);
            if (error)
                fail("flash block staging AHB write error");
        end
        if (flash_changed_count == old_changed_count)
            fail("program did not report flash_changed");
        ahb_read(1'b0, XIP_BASE + 32'h4, value, error);
        if (error || (value !== 32'hA5C30001)) begin
            $display("INFO: programmed readback=%08h error=%b",
                     value, error);
            fail("programmed word readback mismatch");
        end

        // Verify translation at the final word of the 8 MiB window.
        ahb_read(1'b0, XIP_BASE + 32'h007F_FFFC, value, error);
        if (error || (value !== 32'hDEADBEEF)) begin
            $display("INFO: final window word=%08h error=%b", value, error);
            fail("8 MiB window end translation mismatch");
        end

        // Sector erase uses a physical 24-bit flash address.
        @(negedge clk);
        erase_address = 24'h000000;
        erase_command = 3'd1;
        erase_req = 1'b1;
        @(posedge clk);
        @(negedge clk);
        erase_req = 1'b0;
        wait_flash_idle;
        ahb_read(1'b0, XIP_BASE + 32'h0, value, error);
        if (error || (value !== 32'hFFFFFFFF)) begin
            $display("INFO: erased readback=%08h error=%b", value, error);
            fail("sector erase did not clear the line");
        end

        // Out-of-window access must terminate with an AHB error.
        ahb_read(1'b0, 32'h0081_0000, value, error);
        if (!error)
            fail("out-of-window flash read did not return an error");

        repeat (20) @(posedge clk);
        if (failures == 0)
            $display("PASS: W25Q64 AHB XIP/program/erase");
        else
            $display("FAIL: W25Q64 AHB test (%0d failures)", failures);
        $finish;
    end

    initial begin
        repeat (300000) @(posedge clk);
        fail("global timeout");
        $finish;
    end
endmodule
