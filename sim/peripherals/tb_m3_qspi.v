`timescale 1ns/1ps

module tb_m3_qspi;
    localparam [11:0] REG_CONTROL    = 12'h000;
    localparam [11:0] REG_STATUS     = 12'h004;
    localparam [11:0] REG_CLOCK_DIV  = 12'h008;
    localparam [11:0] REG_COMMAND    = 12'h00C;
    localparam [11:0] REG_ADDRESS    = 12'h010;
    localparam [11:0] REG_LENGTH     = 12'h014;
    localparam [11:0] REG_TX_DATA    = 12'h018;
    localparam [11:0] REG_RX_DATA    = 12'h01C;
    localparam [11:0] REG_IRQ_ENABLE = 12'h020;
    localparam [11:0] REG_IRQ_STATUS = 12'h024;
    localparam [11:0] REG_XIP_MODE   = 12'h040;

    localparam [1:0] LANES_1 = 2'd0;
    localparam [1:0] LANES_2 = 2'd1;
    localparam [1:0] LANES_4 = 2'd2;

    reg clk = 1'b0;
    reg reset_n = 1'b0;
    always #5 clk = ~clk;

    reg [0:0] awid = 1'b0;
    reg [31:0] awaddr = 32'b0;
    reg [3:0] awlen = 4'b0;
    reg [2:0] awsize = 3'b010;
    reg [1:0] awburst = 2'b01;
    reg [2:0] awprot = 3'b0;
    reg awvalid = 1'b0;
    wire awready;
    reg [31:0] wdata = 32'b0;
    reg [3:0] wstrb = 4'hF;
    reg wlast = 1'b1;
    reg wvalid = 1'b0;
    wire wready;
    wire [0:0] bid;
    wire [1:0] bresp;
    wire bvalid;
    reg bready = 1'b1;

    reg [0:0] arid = 1'b0;
    reg [31:0] araddr = 32'b0;
    reg [3:0] arlen = 4'b0;
    reg [2:0] arsize = 3'b010;
    reg [1:0] arburst = 2'b01;
    reg [2:0] arprot = 3'b0;
    reg arvalid = 1'b0;
    wire arready;
    wire [0:0] rid;
    wire [31:0] rdata;
    wire [1:0] rresp;
    wire rlast;
    wire rvalid;
    reg rready = 1'b1;

    wire spi_sclk;
    wire spi_cs_n;
    wire [3:0] spi_io_out;
    wire [3:0] spi_io_oe;
    wire [3:0] spi_io_in;
    wire qspi_irq;

    reg target_oe = 1'b0;
    reg [3:0] target_data = 4'b0;
    reg [7:0] target_shift = 8'b0;
    wire [3:0] io_bus;

    assign io_bus[0] = spi_io_oe[0] ? spi_io_out[0] :
                       target_oe     ? target_data[0] : 1'bz;
    assign io_bus[1] = spi_io_oe[1] ? spi_io_out[1] :
                       target_oe     ? target_data[1] : 1'bz;
    assign io_bus[2] = spi_io_oe[2] ? spi_io_out[2] :
                       target_oe     ? target_data[2] : 1'bz;
    assign io_bus[3] = spi_io_oe[3] ? spi_io_out[3] :
                       target_oe     ? target_data[3] : 1'bz;
    assign spi_io_in = io_bus;

    integer failures = 0;
    integer cs_assertions = 0;
    integer sclk_edges = 0;
    integer index;
    integer cycle_index;
    integer serial_cs_start;
    integer divider_int;
    reg [31:0] value;
    reg [1:0] response;
    reg [7:0] captured_byte;
    reg [31:0] captured_address;
    reg [7:0] expected_data [0:15];
    reg [7:0] response_data [0:15];

    always @(negedge spi_cs_n)
        if (reset_n)
            cs_assertions = cs_assertions + 1;

    always @(posedge spi_sclk or negedge spi_sclk)
        if (reset_n)
            sclk_edges = sclk_edges + 1;

    m3_qspi dut (
        .clk(clk),
        .reset_n(reset_n),
        .s_axi_awid(awid),
        .s_axi_awaddr(awaddr),
        .s_axi_awlen(awlen),
        .s_axi_awsize(awsize),
        .s_axi_awburst(awburst),
        .s_axi_awprot(awprot),
        .s_axi_awvalid(awvalid),
        .s_axi_awready(awready),
        .s_axi_wdata(wdata),
        .s_axi_wstrb(wstrb),
        .s_axi_wlast(wlast),
        .s_axi_wvalid(wvalid),
        .s_axi_wready(wready),
        .s_axi_bid(bid),
        .s_axi_bresp(bresp),
        .s_axi_bvalid(bvalid),
        .s_axi_bready(bready),
        .s_axi_arid(arid),
        .s_axi_araddr(araddr),
        .s_axi_arlen(arlen),
        .s_axi_arsize(arsize),
        .s_axi_arburst(arburst),
        .s_axi_arprot(arprot),
        .s_axi_arvalid(arvalid),
        .s_axi_arready(arready),
        .s_axi_rid(rid),
        .s_axi_rdata(rdata),
        .s_axi_rresp(rresp),
        .s_axi_rlast(rlast),
        .s_axi_rvalid(rvalid),
        .s_axi_rready(rready),
        .s_ahb_haddr(32'b0),
        .s_ahb_hsize(3'b0),
        .s_ahb_htrans(2'b0),
        .s_ahb_hwrite(1'b0),
        .s_ahb_hprot(4'b0),
        .s_ahb_hwdata(32'b0),
        .s_ahb_hstrb(4'b0),
        .s_ahb_hready(1'b0),
        .s_ahb_hreadyout(),
        .s_ahb_hresp(),
        .s_ahb_hrdata(),
        .spi_sclk(spi_sclk),
        .spi_cs_n(spi_cs_n),
        .spi_io_out(spi_io_out),
        .spi_io_oe(spi_io_oe),
        .spi_io_in(spi_io_in),
        .qspi_irq(qspi_irq),
        .shared_flash_busy(1'b0),
        .flash_busy(1'b0),
        .flash_error(1'b0),
        .flash_status_sr1(8'b0),
        .flash_jedec_id(32'b0),
        .flash_quad_enabled(1'b0),
        .flash_debug_program_data(32'b0),
        .flash_debug_program_address(24'b0),
        .flash_debug_program_wstrb(4'b0),
        .flash_debug_program_wire_data(32'b0),
        .flash_erase_req(),
        .flash_erase_command(),
        .flash_erase_address(),
        .flash_id_req(),
        .flash_quad_enable_req(),
        .flash_wren_req(),
        .flash_reset_req(),
        .flash_error_clear(),
        .indirect_busy()
    );

    task fail;
        input [8*96-1:0] message;
        begin
            $display("FAIL: %0s", message);
            failures = failures + 1;
        end
    endtask

    task axi_write;
        input [31:0] address;
        input [31:0] data;
        input [3:0] strobes;
        output [1:0] write_response;
        begin
            @(negedge clk);
            awaddr = address;
            wdata = data;
            wstrb = strobes;
            awvalid = 1'b1;
            wvalid = 1'b1;
            @(posedge clk);
            while (!(awready && wready)) @(posedge clk);
            @(negedge clk);
            awvalid = 1'b0;
            wvalid = 1'b0;
            wait (bvalid);
            write_response = bresp;
            @(posedge clk);
        end
    endtask

    task axi_read;
        input [31:0] address;
        output [31:0] data;
        output [1:0] read_response;
        begin
            @(negedge clk);
            araddr = address;
            arvalid = 1'b1;
            @(posedge clk);
            while (!arready) @(posedge clk);
            @(negedge clk);
            arvalid = 1'b0;
            wait (rvalid);
            data = rdata;
            read_response = rresp;
            @(posedge clk);
        end
    endtask

    task expect_read;
        input [31:0] address;
        input [31:0] expected;
        input [8*64-1:0] label;
        begin
            axi_read(address, value, response);
            if (response !== 2'b00 || value !== expected) begin
                $display("FAIL: %0s address=%08h expected=%08h actual=%08h resp=%b",
                         label, address, expected, value, response);
                failures = failures + 1;
            end
        end
    endtask

    function [7:0] lane_width;
        input [1:0] lane_code;
        begin
            case (lane_code)
                LANES_1: lane_width = 8'd1;
                LANES_2: lane_width = 8'd2;
                default: lane_width = 8'd4;
            endcase
        end
    endfunction

    function [3:0] lane_mask;
        input [1:0] lane_code;
        begin
            case (lane_code)
                LANES_1: lane_mask = 4'b0001;
                LANES_2: lane_mask = 4'b0011;
                default: lane_mask = 4'b1111;
            endcase
        end
    endfunction

    function [3:0] lane_data;
        input [7:0] byte_value;
        input [1:0] lane_code;
        begin
            case (lane_code)
                LANES_1:
                    lane_data = {3'b0, byte_value[7]};
                LANES_2:
                    lane_data = {2'b0, byte_value[6], byte_value[7]};
                default:
                    lane_data = {
                        byte_value[4], byte_value[5],
                        byte_value[6], byte_value[7]
                    };
            endcase
        end
    endfunction

    function [3:0] captured_lanes;
        input [3:0] bus_value;
        input [1:0] lane_code;
        begin
            case (lane_code)
                LANES_1:
                    captured_lanes = {3'b0, bus_value[0]};
                LANES_2:
                    captured_lanes = {
                        2'b0, bus_value[0], bus_value[1]
                    };
                default:
                    captured_lanes = {
                        bus_value[0], bus_value[1],
                        bus_value[2], bus_value[3]
                    };
            endcase
        end
    endfunction

    function [31:0] command_word;
        input start_bit;
        input read_data;
        input [7:0] opcode;
        input [1:0] cmd_lanes;
        input [1:0] addr_lanes;
        input [1:0] data_lanes;
        input [1:0] spi_mode;
        input [7:0] dummy_cycles;
        begin
            command_word = {
                dummy_cycles, spi_mode, data_lanes, addr_lanes,
                cmd_lanes, opcode, 6'b0, read_data, start_bit
            };
        end
    endfunction

    task wait_leading_edge;
        input [1:0] spi_mode;
        begin
            if (spi_cs_n)
                fail("chip select deasserted before SCLK leading edge");
            if (spi_mode[1])
                @(negedge spi_sclk);
            else
                @(posedge spi_sclk);
            #1;
            if (spi_sclk !== (spi_mode[1] ? 1'b0 : 1'b1))
                fail("SCLK leading edge polarity mismatch");
        end
    endtask

    task wait_sample_edge;
        input [1:0] spi_mode;
        begin
            if (spi_cs_n)
                fail("chip select deasserted during transfer");
            if (spi_mode[0]) begin
                if (spi_mode[1])
                    @(posedge spi_sclk);
                else
                    @(negedge spi_sclk);
            end else begin
                if (spi_mode[1])
                    @(negedge spi_sclk);
                else
                    @(posedge spi_sclk);
            end
            #1;
            if (spi_cs_n)
                fail("chip select deasserted at a sample edge");
        end
    endtask

    task capture_group;
        input [1:0] lane_code;
        begin
            captured_byte =
                (captured_byte << lane_width(lane_code)) |
                captured_lanes(spi_io_in, lane_code);
        end
    endtask

    task serial_transaction;
        input [1:0] cmd_lanes;
        input [1:0] addr_lanes;
        input [1:0] data_lanes;
        input [1:0] spi_mode;
        input [7:0] expected_opcode;
        input [31:0] expected_address;
        input [7:0] dummy_cycles;
        input read_data;
        input integer transfer_length;
        input integer divider;
        input [8*24-1:0] label;
        begin
            divider_int = (divider == 0) ? 1 : divider;
            target_oe = 1'b0;
            @(negedge spi_cs_n);
            #1;
            serial_cs_start = cs_assertions;
            if (spi_cs_n !== 1'b0)
                fail("chip select did not remain asserted");
            if (spi_sclk !== spi_mode[1])
                fail("SCLK did not start at the selected idle polarity");

            // Measure the first leading-to-trailing interval directly. The
            // same visit captures the first group when CPHA samples there.
            captured_byte = 8'b0;
            wait_leading_edge(spi_mode);
            if (spi_io_oe !== lane_mask(cmd_lanes)) begin
                $display("INFO: %0s command OE expected=%b actual=%b",
                         label, lane_mask(cmd_lanes), spi_io_oe);
                fail("command phase output-enable mismatch");
            end
            if (!spi_mode[0])
                capture_group(cmd_lanes);
            repeat (divider_int) @(posedge clk);
            #1;
            if (spi_sclk !== spi_mode[1]) begin
                $display("INFO: %0s divider=%0d SCLK polarity actual=%b",
                         label, divider_int, spi_sclk);
                fail("SCLK half-period did not match CLOCK_DIV");
            end
            if (spi_mode[0])
                capture_group(cmd_lanes);

            for (cycle_index = 1;
                 cycle_index < (8 / lane_width(cmd_lanes));
                 cycle_index = cycle_index + 1) begin
                wait_sample_edge(spi_mode);
                if (spi_io_oe !== lane_mask(cmd_lanes))
                    fail("command phase output-enable changed mid-byte");
                capture_group(cmd_lanes);
            end
            if (captured_byte !== expected_opcode) begin
                $display("INFO: %0s opcode expected=%02h actual=%02h",
                         label, expected_opcode, captured_byte);
                fail("command opcode lane decode mismatch");
            end

            captured_address = 32'b0;
            for (index = 0; index < 4; index = index + 1) begin
                captured_byte = 8'b0;
                for (cycle_index = 0;
                     cycle_index < (8 / lane_width(addr_lanes));
                     cycle_index = cycle_index + 1) begin
                    wait_sample_edge(spi_mode);
                    if (spi_io_oe !== lane_mask(addr_lanes))
                        fail("address phase output-enable mismatch");
                    capture_group(addr_lanes);
                end
                captured_address =
                    (captured_address << 8) | captured_byte;
            end
            if (captured_address !== expected_address) begin
                $display("INFO: %0s address expected=%08h actual=%08h",
                         label, expected_address, captured_address);
                fail("address bytes were not decoded MSB first");
            end

            for (index = 0; index < dummy_cycles; index = index + 1) begin
                wait_sample_edge(spi_mode);
                if (spi_io_oe !== 4'b0)
                    fail("dummy phase did not release all data lanes");
            end

            target_oe = read_data;
            for (index = 0; index < transfer_length;
                 index = index + 1) begin
                captured_byte = 8'b0;
                if (read_data)
                    target_shift = response_data[index];
                for (cycle_index = 0;
                     cycle_index < (8 / lane_width(data_lanes));
                     cycle_index = cycle_index + 1) begin
                    if (read_data) begin
                        target_data = lane_data(target_shift, data_lanes);
                        target_oe = 1'b1;
                    end
                    wait_sample_edge(spi_mode);
                    if (read_data) begin
                        if (spi_io_oe !== 4'b0)
                            fail("read-data phase left a lane driven");
                    end else begin
                        if (spi_io_oe !== lane_mask(data_lanes))
                            fail("write-data output-enable mismatch");
                        capture_group(data_lanes);
                    end
                    if (read_data)
                        target_shift =
                            target_shift << lane_width(data_lanes);
                end
                if (!read_data && captured_byte !== expected_data[index]) begin
                    $display("INFO: %0s data[%0d] expected=%02h actual=%02h",
                             label, index, expected_data[index],
                             captured_byte);
                    fail("write-data lane decode or byte order mismatch");
                end
            end

            if (spi_cs_n !== 1'b1)
                @(posedge spi_cs_n);
            #1;
            target_oe = 1'b0;
            if (spi_sclk !== spi_mode[1])
                fail("SCLK did not return to idle after chip select");
            if (cs_assertions !== serial_cs_start)
                fail("transaction did not use exactly one chip-select frame");
        end
    endtask

    task launch_and_check;
        input [31:0] command;
        input [1:0] cmd_lanes;
        input [1:0] addr_lanes;
        input [1:0] data_lanes;
        input [1:0] spi_mode;
        input [7:0] expected_opcode;
        input [31:0] expected_address;
        input [7:0] dummy_cycles;
        input read_data;
        input integer transfer_length;
        input integer divider;
        input [8*24-1:0] label;
        begin
            fork
                axi_write(REG_COMMAND, command, 4'hF, response);
                serial_transaction(
                    cmd_lanes, addr_lanes, data_lanes, spi_mode,
                    expected_opcode, expected_address, dummy_cycles,
                    read_data, transfer_length, divider, label
                );
            join
            if (response !== 2'b00)
                fail("COMMAND AXI write did not return OKAY");
        end
    endtask

    initial begin
        repeat (3) @(posedge clk);
        reset_n = 1'b1;
        repeat (2) @(posedge clk);

        expect_read(REG_CONTROL, 32'h0000_0000, "reset CONTROL");
        expect_read(REG_STATUS, 32'h0000_0014,
                    "reset STATUS empty FIFOs");
        expect_read(REG_CLOCK_DIV, 32'h0000_0000, "reset CLOCK_DIV");
        expect_read(REG_LENGTH, 32'h0000_0000, "reset LENGTH");
        expect_read(REG_TX_DATA, 32'h0000_0000,
                    "TX_DATA read returns zero");
        expect_read(REG_RX_DATA, 32'h0000_0000,
                    "empty RX_DATA read returns zero");
        expect_read(REG_XIP_MODE, 32'h0000_0001,
                    "reset XIP_MODE defaults to dual");
        axi_write(REG_XIP_MODE, 32'h0000_0000, 4'h1, response);
        expect_read(REG_XIP_MODE, 32'h0000_0000,
                    "XIP_MODE selects single");
        axi_write(REG_XIP_MODE, 32'h0000_0003, 4'h1, response);
        expect_read(REG_XIP_MODE, 32'h0000_0001,
                    "XIP_MODE reserves upper bits and restores dual");

        axi_write(REG_CONTROL, 32'h0002_0001, 4'hF, response);
        if (response !== 2'b00)
            fail("CONTROL enable/mode write failed");
        expect_read(REG_STATUS, 32'h0002_0014,
                    "STATUS mirrors CONTROL SPI_MODE");

        for (index = 0; index < 16; index = index + 1)
            axi_write(REG_TX_DATA, 32'h0000_00A0 + index[31:0],
                      4'h1, response);
        expect_read(REG_STATUS, 32'h0002_0018,
                    "full TX FIFO status");
        axi_write(REG_TX_DATA, 32'h0000_00EE, 4'h1, response);
        expect_read(REG_STATUS, 32'h0002_0018,
                    "full TX FIFO ignored extra write");

        axi_write(REG_IRQ_ENABLE, 32'h0000_0003, 4'hF, response);

        // Single-lane, mode 0, divider 0 (one system clock per half-period).
        expected_data[0] = 8'hA0;
        expected_data[1] = 8'hA1;
        expected_data[2] = 8'hA2;
        axi_write(REG_CLOCK_DIV, 32'h0000_0000, 4'hF, response);
        axi_write(REG_ADDRESS, 32'h0000_0024, 4'hF, response);
        axi_write(REG_LENGTH, 32'h0000_0003, 4'hF, response);
        launch_and_check(
            command_word(1'b1, 1'b0, 8'h03, LANES_1, LANES_1,
                         LANES_1, 2'd0, 8'd2),
            LANES_1, LANES_1, LANES_1, 2'd0,
            8'h03, 32'h0000_0024, 8'd2, 1'b0, 3, 0, "single mode0"
        );
        repeat (3) @(posedge clk);
        expect_read(REG_STATUS, 32'h0002_0D12,
                    "single transfer done/count status");
        if (!qspi_irq)
            fail("DONE interrupt did not assert qspi_irq");
        expect_read(REG_IRQ_STATUS, 32'h0000_0001,
                    "DONE IRQ sticky status");
        axi_write(REG_IRQ_STATUS, 32'h0000_0001, 4'h1, response);
        repeat (2) @(posedge clk);
        if (qspi_irq)
            fail("DONE IRQ W1C left qspi_irq asserted");
        expect_read(REG_STATUS, 32'h0002_0D12,
                    "IRQ_STATUS clear leaves STATUS DONE sticky");
        axi_write(REG_STATUS, 32'h0000_0002, 4'h1, response);
        expect_read(REG_STATUS, 32'h0002_0D10,
                    "STATUS DONE W1C");

        // Dual-lane, mode 1, divider 2.
        expected_data[0] = 8'hA3;
        expected_data[1] = 8'hA4;
        axi_write(REG_CLOCK_DIV, 32'h0000_0002, 4'hF, response);
        axi_write(REG_ADDRESS, 32'h1234_5678, 4'hF, response);
        axi_write(REG_LENGTH, 32'h0000_0002, 4'hF, response);
        launch_and_check(
            command_word(1'b1, 1'b0, 8'hAB, LANES_2, LANES_2,
                         LANES_2, 2'd1, 8'd3),
            LANES_2, LANES_2, LANES_2, 2'd1,
            8'hAB, 32'h1234_5678, 8'd3, 1'b0, 2, 2, "dual mode1"
        );
        repeat (3) @(posedge clk);
        expect_read(REG_STATUS, 32'h0002_0B12,
                    "dual transfer done/count status");
        axi_write(REG_IRQ_STATUS, 32'h0000_0001, 4'h1, response);
        axi_write(REG_STATUS, 32'h0000_0002, 4'h1, response);

        // Quad-lane read, mode 3, divider 3. The SCLK target encodes RX input
        // on IO0 first, followed by IO1, IO2, and IO3 for each nibble.
        response_data[0] = 8'hDE;
        response_data[1] = 8'hAD;
        response_data[2] = 8'hBE;
        response_data[3] = 8'hEF;
        axi_write(REG_CLOCK_DIV, 32'h0000_0003, 4'hF, response);
        axi_write(REG_ADDRESS, 32'h89AB_CDEF, 4'hF, response);
        axi_write(REG_LENGTH, 32'h0000_0004, 4'hF, response);
        launch_and_check(
            command_word(1'b1, 1'b1, 8'hEB, LANES_4, LANES_4,
                         LANES_4, 2'd3, 8'd4),
            LANES_4, LANES_4, LANES_4, 2'd3,
            8'hEB, 32'h89AB_CDEF, 8'd4, 1'b1, 4, 3, "quad read mode3"
        );
        repeat (3) @(posedge clk);
        expect_read(REG_STATUS, 32'h0002_4B02,
                    "quad read done/count status");
        for (index = 0; index < 4; index = index + 1) begin
            axi_read(REG_RX_DATA, value, response);
            if (response !== 2'b00 || value[7:0] !== response_data[index]) begin
                $display("INFO: RX[%0d] expected=%02h actual=%02h",
                         index, response_data[index], value[7:0]);
                fail("RX FIFO lane encode or byte order mismatch");
            end
        end
        expect_read(REG_RX_DATA, 32'h0000_0000,
                    "empty RX FIFO read after pop");
        axi_write(REG_IRQ_STATUS, 32'h0000_0001, 4'h1, response);
        axi_write(REG_STATUS, 32'h0000_0002, 4'h1, response);

        // Mixed phase widths: command 1 lane, address 2 lanes, data 4 lanes.
        expected_data[0] = 8'hA5;
        expected_data[1] = 8'hA6;
        expected_data[2] = 8'hA7;
        expected_data[3] = 8'hA8;
        axi_write(REG_CLOCK_DIV, 32'h0000_0001, 4'hF, response);
        axi_write(REG_ADDRESS, 32'h0BAD_F00D, 4'hF, response);
        axi_write(REG_LENGTH, 32'h0000_0004, 4'hF, response);
        launch_and_check(
            command_word(1'b1, 1'b0, 8'h5A, LANES_1, LANES_2,
                         LANES_4, 2'd2, 8'd1),
            LANES_1, LANES_2, LANES_4, 2'd2,
            8'h5A, 32'h0BAD_F00D, 8'd1, 1'b0, 4, 1, "mixed mode2"
        );
        repeat (3) @(posedge clk);
        expect_read(REG_STATUS, 32'h0002_0712,
                    "mixed transfer done/count status");
        axi_write(REG_IRQ_STATUS, 32'h0000_0001, 4'h1, response);
        axi_write(REG_STATUS, 32'h0000_0002, 4'h1, response);

        // Out-of-range LENGTH must set COMMAND_ERROR without any SCLK or CS
        // activity and must leave all remaining TX bytes queued.
        serial_cs_start = cs_assertions;
        index = sclk_edges;
        axi_write(REG_LENGTH, 32'h0000_0000, 4'hF, response);
        axi_write(REG_COMMAND,
                  command_word(1'b1, 1'b0, 8'h02, LANES_1, LANES_1,
                               LANES_1, 2'd0, 8'd0),
                  4'hF, response);
        repeat (20) @(posedge clk);
        if (cs_assertions != serial_cs_start || sclk_edges != index)
            fail("invalid LENGTH generated external bus activity");
        expect_read(REG_STATUS, 32'h0002_0750,
                    "invalid LENGTH COMMAND_ERROR status");
        expect_read(REG_IRQ_STATUS, 32'h0000_0002,
                    "command-error IRQ status");
        if (!qspi_irq)
            fail("COMMAND_ERROR did not assert qspi_irq");
        axi_write(REG_IRQ_STATUS, 32'h0000_0002, 4'h1, response);
        axi_write(REG_STATUS, 32'h0000_0040, 4'h1, response);
        if (qspi_irq)
            fail("command-error IRQ W1C left qspi_irq asserted");

        // Illegal lane selection also has no partial external transfer.
        serial_cs_start = cs_assertions;
        index = sclk_edges;
        axi_write(REG_LENGTH, 32'h0000_0001, 4'hF, response);
        axi_write(REG_COMMAND,
                  command_word(1'b1, 1'b0, 8'h01, 2'b11, LANES_1,
                               LANES_1, 2'd0, 8'd0),
                  4'hF, response);
        repeat (20) @(posedge clk);
        if (cs_assertions != serial_cs_start || sclk_edges != index)
            fail("illegal lane selection generated external bus activity");
        expect_read(REG_STATUS, 32'h0002_0750,
                    "illegal lane COMMAND_ERROR status");
        axi_write(REG_IRQ_STATUS, 32'h0000_0002, 4'h1, response);
        axi_write(REG_STATUS, 32'h0000_0040, 4'h1, response);

        // A read must launch with an empty TX FIFO: read-only commands do
        // not preload or consume transmit data.
        @(negedge clk);
        reset_n = 1'b0;
        repeat (3) @(posedge clk);
        @(negedge clk);
        reset_n = 1'b1;
        repeat (2) @(posedge clk);
        expect_read(REG_STATUS, 32'h0000_0014,
                    "reset before empty-FIFO read");
        axi_write(REG_CONTROL, 32'h0000_0001, 4'hF, response);
        axi_write(REG_CLOCK_DIV, 32'h0000_0000, 4'hF, response);
        axi_write(REG_ADDRESS, 32'h1234_5678, 4'hF, response);
        axi_write(REG_LENGTH, 32'h0000_0002, 4'hF, response);
        response_data[0] = 8'h5A;
        response_data[1] = 8'hC3;
        launch_and_check(
            command_word(1'b1, 1'b1, 8'h03, LANES_1, LANES_1,
                         LANES_1, 2'd0, 8'd0),
            LANES_1, LANES_1, LANES_1, 2'd0,
            8'h03, 32'h1234_5678, 8'd0, 1'b1, 2, 0,
            "empty-FIFO read"
        );
        repeat (3) @(posedge clk);
        expect_read(REG_STATUS, 32'h0000_2006,
                    "empty-FIFO read completion");
        for (index = 0; index < 2; index = index + 1) begin
            axi_read(REG_RX_DATA, value, response);
            if (response !== 2'b00 || value[7:0] !== response_data[index])
                fail("empty-FIFO read returned incorrect data");
        end

        axi_write(32'h0000_0100, 32'h1234_5678, 4'hF, response);
        if (response !== 2'b10)
            fail("unmapped QSPI write did not return SLVERR");
        axi_read(32'h0000_0100, value, response);
        if (response !== 2'b10)
            fail("unmapped QSPI read did not return SLVERR");
        axi_read(32'h0000_0002, value, response);
        if (response !== 2'b10)
            fail("unaligned QSPI read did not return SLVERR");

        if (failures == 0)
            $display("PASS: QSPI AXI/FIFO/mode/lane/IRQ behavior");
        else
            $display("FAIL: QSPI test (%0d failures)", failures);
        $finish;
    end

    initial begin
        repeat (20000) @(posedge clk);
        fail("global timeout");
        $finish;
    end
endmodule
