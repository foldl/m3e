`timescale 1ns/1ps

module tb_m3_swd_request;
    localparam [31:0] EXPECTED_DPIDR = 32'h2BA0_1477;
    localparam [2:0]  ACK_OK         = 3'b001;
    localparam [2:0]  ACK_WAIT       = 3'b010;

    reg clk;
    reg reset_n;
    reg swclk;
    wire swdio;
    reg swdio_oe;
    reg swdio_drive;

    wire m_apb_psel;
    wire m_apb_penable;
    wire m_apb_pwrite;
    wire [31:0] m_apb_paddr;
    wire [31:0] m_apb_pwdata;
    wire [3:0] m_apb_pstrb;
    wire m_apb_pready;
    wire [31:0] m_apb_prdata;
    wire m_apb_pslverr;
    wire ap_busy;

    integer failures;
    integer spin;
    reg [31:0] read_value;
    reg [2:0] ack;
    reg sampled_value;
    reg parity_ok;

    assign swdio = swdio_oe ? swdio_drive : 1'bz;
    pullup (swdio);

    always #5 clk = ~clk;

    m3_swj_dp dut (
        .clk(clk),
        .reset_n(reset_n),
        .swclk(swclk),
        .swdio(swdio),
        .tck(1'b0),
        .tms(1'b0),
        .tdi(1'b0),
        .tdo(),
        .m_apb_psel(m_apb_psel),
        .m_apb_penable(m_apb_penable),
        .m_apb_pwrite(m_apb_pwrite),
        .m_apb_paddr(m_apb_paddr),
        .m_apb_pwdata(m_apb_pwdata),
        .m_apb_pstrb(m_apb_pstrb),
        .m_apb_pready(m_apb_pready),
        .m_apb_prdata(m_apb_prdata),
        .m_apb_pslverr(m_apb_pslverr),
        .ap_busy(ap_busy)
    );

    m3_dap_apb_memory #(
        .WAIT_CYCLES(1)
    ) apb_memory (
        .clk(clk),
        .reset_n(reset_n),
        .psel(m_apb_psel),
        .penable(m_apb_penable),
        .pwrite(m_apb_pwrite),
        .paddr(m_apb_paddr),
        .pwdata(m_apb_pwdata),
        .pstrb(m_apb_pstrb),
        .stall(1'b0),
        .pready(m_apb_pready),
        .prdata(m_apb_prdata),
        .pslverr(m_apb_pslverr),
        .wait_seen(),
        .access_seen()
    );

    `include "m3_swd_host_model.vh"

    task check_value;
        input [31:0] expected;
        input [31:0] actual;
        input [255:0] label;
        begin
            if (expected !== actual) begin
                $display("FAIL: %0s expected=%08h actual=%08h",
                         label, expected, actual);
                failures = failures + 1;
            end
        end
    endtask

    // The request vectors are hard-coded so this bench does not reproduce
    // RnW or parity mistakes made by the helper host model.
    task raw_transfer;
        input [7:0]  request;
        input        is_write;
        input [31:0] write_data;
        output [2:0] transfer_ack;
        output [31:0] transfer_data;
        output       transfer_parity_ok;
        integer bit_index;
        reg [31:0] shifted_data;
        reg received_parity;
        begin
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1)
                swd_cycle(1'b1, request[bit_index], sampled_value);

            swd_cycle(1'b0, 1'b0, sampled_value);
            for (bit_index = 0; bit_index < 3; bit_index = bit_index + 1) begin
                swd_cycle(1'b0, 1'b0, sampled_value);
                transfer_ack[bit_index] = sampled_value;
            end

            transfer_data = 32'b0;
            transfer_parity_ok = 1'b1;
            if (transfer_ack == ACK_OK) begin
                if (is_write) begin
                    swd_cycle(1'b0, 1'b0, sampled_value);
                    for (bit_index = 0; bit_index < 32;
                         bit_index = bit_index + 1)
                        swd_cycle(1'b1, write_data[bit_index],
                                  sampled_value);
                    swd_cycle(1'b1, ^write_data, sampled_value);
                end else begin
                    shifted_data = 32'b0;
                    for (bit_index = 0; bit_index < 32;
                         bit_index = bit_index + 1) begin
                        swd_cycle(1'b0, 1'b0, sampled_value);
                        shifted_data[bit_index] = sampled_value;
                    end
                    swd_cycle(1'b0, 1'b0, received_parity);
                    transfer_data = shifted_data;
                    transfer_parity_ok =
                        (^{shifted_data, received_parity} == 1'b0);
                    swd_cycle(1'b0, 1'b0, sampled_value);
                end
            end
            swd_idle(2);
        end
    endtask

    task raw_read_poll;
        input [7:0] request;
        output [31:0] value;
        output [2:0] final_ack;
        integer attempt;
        reg done;
        begin
            done = 1'b0;
            value = 32'b0;
            final_ack = ACK_WAIT;
            for (attempt = 0; attempt < 8 && !done; attempt = attempt + 1) begin
                raw_transfer(request, 1'b0, 32'b0, final_ack, value,
                             parity_ok);
                if (final_ack == ACK_OK)
                    done = 1'b1;
                else
                    swd_idle(1);
            end
        end
    endtask

    task wait_for_ap_idle;
        begin
            spin = 0;
            while (ap_busy && spin < 32) begin
                swd_idle(1);
                spin = spin + 1;
            end
            if (ap_busy) begin
                $display("FAIL: AP remained busy");
                failures = failures + 1;
            end
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        swclk = 1'b0;
        swdio_oe = 1'b0;
        swdio_drive = 1'b0;
        failures = 0;

        repeat (5) @(negedge clk);
        reset_n = 1'b1;
        repeat (3) @(negedge clk);

        swd_line_reset_no_delimiter;
        swd_jtag_to_swd;
        swd_line_reset;

        // DPIDR read: Start=1, APnDP=0, RnW=1, A[3:2]=0, P=1.
        raw_transfer(8'b1010_0101, 1'b0, 32'b0,
                     ack, read_value, parity_ok);
        check_value(ACK_OK, {29'b0, ack}, "raw DPIDR ACK");
        check_value(1'b1, parity_ok, "raw DPIDR data parity");
        check_value(EXPECTED_DPIDR, read_value, "raw DPIDR data");

        // CTRL/STAT write: RnW=0, A[3:2]=1, P=1.
        raw_transfer(8'b1010_1001, 1'b1, 32'h5000_0000,
                     ack, read_value, parity_ok);
        check_value(ACK_OK, {29'b0, ack}, "raw CTRL/STAT write ACK");

        // CTRL/STAT read: RnW=1, A[3:2]=1, P=0.
        raw_transfer(8'b1000_1101, 1'b0, 32'b0,
                     ack, read_value, parity_ok);
        check_value(ACK_OK, {29'b0, ack}, "raw CTRL/STAT read ACK");
        check_value(32'hF000_0000, read_value, "raw CTRL/STAT data");

        // SELECT write: A[3:2]=2 selects AP bank zero.
        raw_transfer(8'b1011_0001, 1'b1, 32'b0,
                     ack, read_value, parity_ok);
        check_value(ACK_OK, {29'b0, ack}, "raw SELECT write ACK");

        // AP DRW write: APnDP=1, RnW=0, A[3:2]=3, P=1.
        raw_transfer(8'b1011_1011, 1'b1, 32'hCAFE_BABE,
                     ack, read_value, parity_ok);
        check_value(ACK_OK, {29'b0, ack}, "raw AP DRW write ACK");
        swd_idle(4);
        wait_for_ap_idle;

        // AP DRW read: APnDP=1, RnW=1, A[3:2]=3, P=0.
        raw_read_poll(8'b1001_1111, read_value, ack);
        check_value(ACK_OK, {29'b0, ack}, "raw AP DRW read ACK");
        check_value(1'b1, parity_ok, "raw AP DRW read parity");
        check_value(32'hCAFE_BABE, read_value, "raw AP DRW read data");

        if (failures == 0)
            $display("PASS: m3_swd_request");
        else
            $display("FAIL: m3_swd_request (%0d failures)", failures);
        $finish;
    end
endmodule
