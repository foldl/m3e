`timescale 1ns/1ps

// 32-pad AHB-Lite/AXI4 GPIO controller.
//
// The AXI4 register adapter converts one-beat bus accesses into a held
// register request. DIR selects output drivers, while IN always reports the
// raw pad value so software can use the block for low-latency bit-banging.
module m3_gpio #(
    parameter USE_AHB = 0
) (
    input  wire        clk,
    input  wire        reset_n,

    input  wire [0:0]  s_axi_awid,
    input  wire [31:0] s_axi_awaddr,
    input  wire [3:0]  s_axi_awlen,
    input  wire [2:0]  s_axi_awsize,
    input  wire [1:0]  s_axi_awburst,
    input  wire [2:0]  s_axi_awprot,
    input  wire        s_axi_awvalid,
    output wire        s_axi_awready,
    input  wire [31:0] s_axi_wdata,
    input  wire [3:0]  s_axi_wstrb,
    input  wire        s_axi_wlast,
    input  wire        s_axi_wvalid,
    output wire        s_axi_wready,
    output wire [0:0]  s_axi_bid,
    output wire [1:0]  s_axi_bresp,
    output wire        s_axi_bvalid,
    input  wire        s_axi_bready,

    input  wire [0:0]  s_axi_arid,
    input  wire [31:0] s_axi_araddr,
    input  wire [3:0]  s_axi_arlen,
    input  wire [2:0]  s_axi_arsize,
    input  wire [1:0]  s_axi_arburst,
    input  wire [2:0]  s_axi_arprot,
    input  wire        s_axi_arvalid,
    output wire        s_axi_arready,
    output wire [0:0]  s_axi_rid,
    output wire [31:0] s_axi_rdata,
    output wire [1:0]  s_axi_rresp,
    output wire        s_axi_rlast,
    output wire        s_axi_rvalid,
    input  wire        s_axi_rready,

    input  wire [31:0] s_ahb_haddr,
    input  wire [2:0]  s_ahb_hsize,
    input  wire [1:0]  s_ahb_htrans,
    input  wire        s_ahb_hwrite,
    input  wire [3:0]  s_ahb_hprot,
    input  wire [31:0] s_ahb_hwdata,
    input  wire [3:0]  s_ahb_hstrb,
    input  wire        s_ahb_hready,
    output wire        s_ahb_hreadyout,
    output wire        s_ahb_hresp,
    output wire [31:0] s_ahb_hrdata,

    inout  wire [31:0] gpio_pad,
    output wire        gpio_irq
);
    localparam [11:0] REG_DIR        = 12'h000;
    localparam [11:0] REG_OUT        = 12'h004;
    localparam [11:0] REG_IN         = 12'h008;
    localparam [11:0] REG_SET        = 12'h00C;
    localparam [11:0] REG_CLR        = 12'h010;
    localparam [11:0] REG_TOGGLE     = 12'h014;
    localparam [11:0] REG_INT_ENABLE = 12'h018;
    localparam [11:0] REG_INT_RISE   = 12'h01C;
    localparam [11:0] REG_INT_FALL   = 12'h020;
    localparam [11:0] REG_INT_STATUS = 12'h024;

    wire        reg_req;
    wire        reg_we;
    wire [31:0] reg_addr;
    wire [31:0] reg_wdata;
    wire [3:0]  reg_wstrb;
    reg  [31:0] reg_rdata;
    wire        reg_ready;
    wire        reg_error;

    wire [11:0] register_offset = reg_addr[11:0];
    wire        address_aligned = (register_offset[1:0] == 2'b00);
    wire        valid_register =
        (register_offset == REG_DIR) ||
        (register_offset == REG_OUT) ||
        (register_offset == REG_IN) ||
        (register_offset == REG_SET) ||
        (register_offset == REG_CLR) ||
        (register_offset == REG_TOGGLE) ||
        (register_offset == REG_INT_ENABLE) ||
        (register_offset == REG_INT_RISE) ||
        (register_offset == REG_INT_FALL) ||
        (register_offset == REG_INT_STATUS);

    reg [31:0] direction_q;
    reg [31:0] output_q;
    reg [31:0] interrupt_enable_q;
    reg [31:0] interrupt_rise_enable_q;
    reg [31:0] interrupt_fall_enable_q;
    reg [31:0] interrupt_status_q;
    reg [31:0] pad_previous_q;
    reg [31:0] write_mask;

    wire [31:0] rising_edges = gpio_pad & ~pad_previous_q;
    wire [31:0] falling_edges = ~gpio_pad & pad_previous_q;
    wire [31:0] edge_events =
        (rising_edges & interrupt_rise_enable_q) |
        (falling_edges & interrupt_fall_enable_q);
    wire        status_write =
        reg_req && reg_ready && reg_we &&
        (register_offset == REG_INT_STATUS);
    wire [31:0] status_clear_mask =
        status_write ? (reg_wdata & write_mask) : 32'b0;
    wire [31:0] interrupt_status_next =
        (interrupt_status_q & ~status_clear_mask) | edge_events;

    assign reg_ready = reg_req && address_aligned && valid_register;
    assign reg_error = reg_req && (!address_aligned || !valid_register);

    assign gpio_irq = |(interrupt_status_q & interrupt_enable_q);

    genvar pad_index;
    generate
        for (pad_index = 0; pad_index < 32; pad_index = pad_index + 1) begin: pads
            assign gpio_pad[pad_index] =
                direction_q[pad_index] ? output_q[pad_index] : 1'bz;
        end
    endgenerate

    always @* begin
        write_mask = {
            {8{reg_wstrb[3]}},
            {8{reg_wstrb[2]}},
            {8{reg_wstrb[1]}},
            {8{reg_wstrb[0]}}
        };

        case (register_offset)
            REG_DIR:        reg_rdata = direction_q;
            REG_OUT:        reg_rdata = output_q;
            REG_IN:         reg_rdata = gpio_pad;
            REG_SET:        reg_rdata = output_q;
            REG_CLR:        reg_rdata = output_q;
            REG_TOGGLE:     reg_rdata = output_q;
            REG_INT_ENABLE: reg_rdata = interrupt_enable_q;
            REG_INT_RISE:   reg_rdata = interrupt_rise_enable_q;
            REG_INT_FALL:   reg_rdata = interrupt_fall_enable_q;
            REG_INT_STATUS: reg_rdata = interrupt_status_q;
            default:        reg_rdata = 32'b0;
        endcase
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            direction_q             <= 32'b0;
            output_q                <= 32'b0;
            interrupt_enable_q      <= 32'b0;
            interrupt_rise_enable_q <= 32'b0;
            interrupt_fall_enable_q <= 32'b0;
            interrupt_status_q      <= 32'b0;
            pad_previous_q          <= 32'b0;
        end else begin
            pad_previous_q     <= gpio_pad;
            interrupt_status_q <= interrupt_status_next;

            if (reg_req && reg_ready && reg_we) begin
                case (register_offset)
                    REG_DIR:
                        direction_q <=
                            (direction_q & ~write_mask) |
                            (reg_wdata & write_mask);

                    REG_OUT:
                        output_q <=
                            (output_q & ~write_mask) |
                            (reg_wdata & write_mask);

                    REG_SET:
                        output_q <= output_q |
                                    (reg_wdata & write_mask);

                    REG_CLR:
                        output_q <= output_q &
                                    ~(reg_wdata & write_mask);

                    REG_TOGGLE:
                        output_q <= output_q ^
                                    (reg_wdata & write_mask);

                    REG_INT_ENABLE:
                        interrupt_enable_q <=
                            (interrupt_enable_q & ~write_mask) |
                            (reg_wdata & write_mask);

                    REG_INT_RISE:
                        interrupt_rise_enable_q <=
                            (interrupt_rise_enable_q & ~write_mask) |
                            (reg_wdata & write_mask);

                    REG_INT_FALL:
                        interrupt_fall_enable_q <=
                            (interrupt_fall_enable_q & ~write_mask) |
                            (reg_wdata & write_mask);

                    default: begin
                    end
                endcase
            end
        end
    end

    generate
        if (USE_AHB) begin : g_ahb_register_slave
            m3_ahb_lite_register_slave ahb_register_slave (
                .clk(clk),
                .reset_n(reset_n),
                .s_ahb_haddr(s_ahb_haddr),
                .s_ahb_hsize(s_ahb_hsize),
                .s_ahb_htrans(s_ahb_htrans),
                .s_ahb_hwrite(s_ahb_hwrite),
                .s_ahb_hprot(s_ahb_hprot),
                .s_ahb_hwdata(s_ahb_hwdata),
                .s_ahb_hstrb(s_ahb_hstrb),
                .s_ahb_hready(s_ahb_hready),
                .s_ahb_hreadyout(s_ahb_hreadyout),
                .s_ahb_hresp(s_ahb_hresp),
                .s_ahb_hrdata(s_ahb_hrdata),
                .reg_req(reg_req),
                .reg_we(reg_we),
                .reg_addr(reg_addr),
                .reg_wdata(reg_wdata),
                .reg_wstrb(reg_wstrb),
                .reg_rdata(reg_rdata),
                .reg_ready(reg_ready),
                .reg_error(reg_error)
            );

            assign s_axi_awready = 1'b0;
            assign s_axi_wready  = 1'b0;
            assign s_axi_bid     = 1'b0;
            assign s_axi_bresp   = 2'b10;
            assign s_axi_bvalid  = 1'b0;
            assign s_axi_arready = 1'b0;
            assign s_axi_rid     = 1'b0;
            assign s_axi_rdata   = 32'b0;
            assign s_axi_rresp   = 2'b10;
            assign s_axi_rlast   = 1'b0;
            assign s_axi_rvalid  = 1'b0;
        end else begin : g_axi_register_slave
            m3_axi4_register_slave axi_register_slave (
                .clk(clk),
                .reset_n(reset_n),
                .s_axi_awid(s_axi_awid),
                .s_axi_awaddr(s_axi_awaddr),
                .s_axi_awlen(s_axi_awlen),
                .s_axi_awsize(s_axi_awsize),
                .s_axi_awburst(s_axi_awburst),
                .s_axi_awprot(s_axi_awprot),
                .s_axi_awvalid(s_axi_awvalid),
                .s_axi_awready(s_axi_awready),
                .s_axi_wdata(s_axi_wdata),
                .s_axi_wstrb(s_axi_wstrb),
                .s_axi_wlast(s_axi_wlast),
                .s_axi_wvalid(s_axi_wvalid),
                .s_axi_wready(s_axi_wready),
                .s_axi_bid(s_axi_bid),
                .s_axi_bresp(s_axi_bresp),
                .s_axi_bvalid(s_axi_bvalid),
                .s_axi_bready(s_axi_bready),
                .s_axi_arid(s_axi_arid),
                .s_axi_araddr(s_axi_araddr),
                .s_axi_arlen(s_axi_arlen),
                .s_axi_arsize(s_axi_arsize),
                .s_axi_arburst(s_axi_arburst),
                .s_axi_arprot(s_axi_arprot),
                .s_axi_arvalid(s_axi_arvalid),
                .s_axi_arready(s_axi_arready),
                .s_axi_rid(s_axi_rid),
                .s_axi_rdata(s_axi_rdata),
                .s_axi_rresp(s_axi_rresp),
                .s_axi_rlast(s_axi_rlast),
                .s_axi_rvalid(s_axi_rvalid),
                .s_axi_rready(s_axi_rready),
                .reg_req(reg_req),
                .reg_we(reg_we),
                .reg_addr(reg_addr),
                .reg_wdata(reg_wdata),
                .reg_wstrb(reg_wstrb),
                .reg_rdata(reg_rdata),
                .reg_ready(reg_ready),
                .reg_error(reg_error)
            );

            assign s_ahb_hreadyout = 1'b1;
            assign s_ahb_hresp     = 1'b0;
            assign s_ahb_hrdata    = 32'b0;
        end
    endgenerate
endmodule
