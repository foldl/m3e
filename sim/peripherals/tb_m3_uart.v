`timescale 1ns/1ps

module tb_m3_uart;
    localparam [11:0] REG_DATA       = 12'h000;
    localparam [11:0] REG_STATUS     = 12'h004;
    localparam [11:0] REG_CONTROL    = 12'h008;
    localparam [11:0] REG_BAUDDIV    = 12'h00C;
    localparam [11:0] REG_IRQ_ENABLE = 12'h010;
    localparam [11:0] REG_IRQ_STATUS = 12'h014;

    reg clk = 1'b0;
    reg reset_n = 1'b0;
    always #5 clk = ~clk;

    reg psel = 1'b0;
    reg penable = 1'b0;
    reg pwrite = 1'b0;
    reg [31:0] paddr = 32'b0;
    reg [31:0] pwdata = 32'b0;
    reg [3:0] pstrb = 4'b0;
    wire pready;
    wire [31:0] prdata;
    wire pslverr;

    wire uart_txd;
    reg drive_rxd = 1'b1;
    reg loopback = 1'b0;
    wire uart_rxd = loopback ? uart_txd : drive_rxd;
    wire uart_irq;

    integer failures = 0;
    integer index;
    integer guard;
    reg done;
    reg [31:0] value;
    reg error;
    reg [7:0] captured;

    m3_uart dut (
        .clk(clk),
        .reset_n(reset_n),
        .psel(psel),
        .penable(penable),
        .pwrite(pwrite),
        .paddr(paddr),
        .pwdata(pwdata),
        .pstrb(pstrb),
        .pready(pready),
        .prdata(prdata),
        .pslverr(pslverr),
        .uart_txd(uart_txd),
        .uart_rxd(uart_rxd),
        .uart_irq(uart_irq)
    );

    task fail;
        input [8*96-1:0] message;
        begin
            $display("FAIL: %0s", message);
            failures = failures + 1;
        end
    endtask

    task apb_write;
        input [11:0] offset;
        input [31:0] data;
        input [3:0] strobes;
        begin
            @(negedge clk);
            psel = 1'b1;
            penable = 1'b0;
            pwrite = 1'b1;
            paddr = {20'b0, offset};
            pwdata = data;
            pstrb = strobes;
            @(negedge clk);
            penable = 1'b1;
            #1;
            if (!pready)
                fail("APB write did not assert PREADY");
            if (pslverr)
                fail("APB write unexpectedly asserted PSLVERR");
            @(negedge clk);
            psel = 1'b0;
            penable = 1'b0;
            pwrite = 1'b0;
            pstrb = 4'b0;
        end
    endtask

    task apb_read;
        input [11:0] offset;
        output [31:0] data;
        output error;
        begin
            @(negedge clk);
            psel = 1'b1;
            penable = 1'b0;
            pwrite = 1'b0;
            paddr = {20'b0, offset};
            pwdata = 32'b0;
            pstrb = 4'b0;
            @(negedge clk);
            penable = 1'b1;
            #1;
            data = prdata;
            error = pslverr;
            if (!pready)
                fail("APB read did not assert PREADY");
            @(negedge clk);
            psel = 1'b0;
            penable = 1'b0;
        end
    endtask

    // Verify TX framing independently of the DUT receiver. BAUDDIV is four
    // clocks in this phase, so samples are taken one half-bit after each edge.
    task capture_tx_byte;
        output [7:0] data;
        integer bit_index;
        begin
            @(negedge uart_txd);
            repeat (2) @(posedge clk);
            if (uart_txd)
                fail("transmitted start bit was high at its center");
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                repeat (4) @(posedge clk);
                data[bit_index] = uart_txd;
            end
            repeat (4) @(posedge clk);
            if (!uart_txd)
                fail("transmitted stop bit was low");
        end
    endtask

    task send_rx_bit;
        input bit_value;
        begin
            drive_rxd = bit_value;
            repeat (4) @(posedge clk);
        end
    endtask

    task send_rx_frame;
        input [7:0] data;
        input stop_bit;
        integer bit_index;
        begin
            send_rx_bit(1'b0);
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1)
                send_rx_bit(data[bit_index]);
            send_rx_bit(stop_bit);
            repeat (4) @(posedge clk);
        end
    endtask

    initial begin
        repeat (3) @(posedge clk);
        reset_n = 1'b1;
        repeat (2) @(posedge clk);

        apb_read(REG_STATUS, value, error);
        if (error || value !== 32'h0000_000A)
            fail("reset STATUS was not tx_empty|rx_empty");
        apb_read(REG_CONTROL, value, error);
        if (error || value !== 32'h0)
            fail("reset CONTROL was not zero");
        apb_read(REG_BAUDDIV, value, error);
        if (error || value !== 32'd16)
            fail("reset BAUDDIV was not 16");
        apb_read(12'h018, value, error);
        if (!error)
            fail("unmapped UART register did not assert PSLVERR");

        // Independent transmit-framing test.
        apb_write(REG_BAUDDIV, 32'd4, 4'hF);
        apb_write(REG_CONTROL, 32'h3, 4'hF);
        apb_write(REG_DATA, 32'h0000_00A5, 4'h1);
        capture_tx_byte(captured);
        if (captured !== 8'hA5)
            fail("captured UART TX byte did not match A5");

        guard = 0;
        done = 1'b0;
        while (!done && guard < 100) begin
            apb_read(REG_STATUS, value, error);
            if (!error && value[1])
                done = 1'b1;
            guard = guard + 1;
        end
        if (!done)
            fail("transmitter did not return to empty");
        apb_write(REG_CONTROL, 32'h0, 4'hF);

        // Fill both FIFO boundaries while TX is disabled.
        for (index = 0; index < 16; index = index + 1)
            apb_write(REG_DATA, index[7:0], 4'h1);
        apb_read(REG_STATUS, value, error);
        if (error || value !== 32'h0000_0109) begin
            $display("INFO: TX-full STATUS actual=%08h expected=00000109",
                     value);
            fail("TX FIFO did not report full/count 16");
        end
        apb_write(REG_DATA, 32'h0000_0055, 4'h1);
        apb_read(REG_STATUS, value, error);
        if (!value[16] || value[8:4] !== 5'd16) begin
            $display("INFO: TX-drop STATUS actual=%08h", value);
            fail("TX full write did not set drop without changing count");
        end
        apb_read(REG_IRQ_STATUS, value, error);
        if (!value[4])
            fail("TX drop did not appear in IRQ_STATUS");
        apb_write(REG_IRQ_STATUS, 32'h10, 4'h1);
        apb_read(REG_IRQ_STATUS, value, error);
        if (value[4])
            fail("TX drop W1C did not clear");

        // Drain all 16 queued bytes through the serial loopback.
        apb_write(REG_IRQ_ENABLE, 32'h7, 4'hF);
        loopback = 1'b1;
        apb_write(REG_CONTROL, 32'h7, 4'hF);
        guard = 0;
        done = 1'b0;
        while (!done && guard < 2000) begin
            apb_read(REG_STATUS, value, error);
            if (!error && value[2] && (value[8:4] == 5'd0))
                done = 1'b1;
            guard = guard + 1;
        end
        if (!done)
            fail("loopback drain did not fill RX FIFO and empty TX FIFO");
        if (!uart_irq)
            fail("enabled RX/empty interrupts did not assert uart_irq");

        for (index = 0; index < 16; index = index + 1) begin
            apb_read(REG_DATA, value, error);
            if (error || value[7:0] !== index[7:0])
                fail("loopback RX FIFO data mismatch");
        end

        loopback = 1'b0;
        drive_rxd = 1'b1;
        apb_write(REG_CONTROL, 32'h5, 4'hF);
        apb_write(REG_IRQ_STATUS, 32'h1F, 4'h1);
        repeat (4) @(posedge clk);
        if (uart_irq)
            fail("cleared UART interrupt status left uart_irq asserted");

        // Receive 17 frames. The final frame must set overrun and be dropped.
        for (index = 0; index < 17; index = index + 1)
            send_rx_frame(8'h80 + index[7:0], 1'b1);
        apb_read(REG_STATUS, value, error);
        if (!value[2] || !value[14])
            fail("RX overrun did not set full and overrun status");
        apb_read(REG_IRQ_STATUS, value, error);
        if (!value[2] || !uart_irq)
            fail("RX overrun IRQ status/level mismatch");

        for (index = 0; index < 16; index = index + 1) begin
            apb_read(REG_DATA, value, error);
            if (value[7:0] !== (8'h80 + index[7:0]))
                fail("direct RX FIFO data mismatch");
        end
        apb_read(REG_DATA, value, error);
        if (value !== 32'b0)
            fail("empty RX DATA read was not deterministic zero");

        apb_write(REG_IRQ_STATUS, 32'h0E, 4'h1);
        send_rx_frame(8'h3C, 1'b0);
        apb_read(REG_STATUS, value, error);
        if (!value[15])
            fail("RX framing error did not set frame status");
        apb_read(REG_IRQ_STATUS, value, error);
        if (!value[3])
            fail("RX framing error did not set IRQ_STATUS");
        drive_rxd = 1'b1;

        // Byte strobes must prevent unrelated register bytes from changing.
        apb_write(REG_CONTROL, 32'h0, 4'hF);
        apb_write(REG_CONTROL, 32'h7, 4'h2);
        apb_read(REG_CONTROL, value, error);
        if (value !== 32'b0)
            fail("CONTROL changed without PSTRB[0]");

        if (failures == 0)
            $display("PASS: UART APB/FIFO/TX/RX/IRQ behavior");
        else
            $display("FAIL: UART test (%0d failures)", failures);
        $finish;
    end

    initial begin
        repeat (20000) @(posedge clk);
        fail("global timeout");
        $finish;
    end
endmodule
