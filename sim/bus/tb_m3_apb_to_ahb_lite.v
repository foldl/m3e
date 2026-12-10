`timescale 1ns/1ps

module tb_m3_apb_to_ahb_lite;
    reg clk;
    reg reset_n;

    reg psel;
    reg penable;
    reg pwrite;
    reg [31:0] paddr;
    reg [31:0] pwdata;
    reg [3:0] pstrb;
    wire pready;
    wire [31:0] prdata;
    wire pslverr;

    wire [31:0] htrans_addr;
    wire [2:0] htrans_burst;
    wire [2:0] htrans_size;
    wire [1:0] htrans;
    wire htrans_write;
    wire [3:0] htrans_prot;
    wire [31:0] htrans_wdata;
    wire [3:0] htrans_strb;
    wire htrans_data_phase;
    wire htrans_ready;
    wire htrans_resp;
    wire [31:0] htrans_rdata;

    reg [31:0] memory [0:15];
    reg [31:0] active_addr;
    reg active_write;
    reg active_phase;
    reg error_q;
    integer failures;
    integer index;
    reg [31:0] value;

    assign htrans_ready = 1'b1;
    assign htrans_resp = 1'b0;
    assign htrans_rdata =
        active_phase ? memory[active_addr[5:2]] : 32'b0;

    m3_apb_to_ahb_lite dut (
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
        .m_ahb_haddr(htrans_addr),
        .m_ahb_hburst(htrans_burst),
        .m_ahb_hsize(htrans_size),
        .m_ahb_htrans(htrans),
        .m_ahb_hwrite(htrans_write),
        .m_ahb_hprot(htrans_prot),
        .m_ahb_hwdata(htrans_wdata),
        .m_ahb_hstrb(htrans_strb),
        .m_ahb_data_phase(htrans_data_phase),
        .m_ahb_hready(htrans_ready),
        .m_ahb_hresp(htrans_resp),
        .m_ahb_hrdata(htrans_rdata)
    );

    always #5 clk = ~clk;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            active_phase <= 1'b0;
            active_addr <= 32'b0;
            active_write <= 1'b0;
        end else begin
            if (!active_phase) begin
                if (htrans == 2'b10) begin
                    active_addr <= htrans_addr;
                    active_write <= htrans_write;
                    active_phase <= 1'b1;
                end
            end else begin
                if (active_write)
                    memory[active_addr[5:2]] <= htrans_wdata;
                active_phase <= 1'b0;
            end
        end
    end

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

    task apb_write;
        input [31:0] address;
        input [31:0] data;
        input [3:0] strobes;
        begin
            paddr = address;
            pwdata = data;
            pstrb = strobes;
            pwrite = 1'b1;
            psel = 1'b1;
            penable = 1'b0;
            @(negedge clk);
            penable = 1'b1;
            while (!pready)
                @(negedge clk);
            if (pslverr) begin
                $display("FAIL: APB write error at %08h", address);
                failures = failures + 1;
            end
            psel = 1'b0;
            penable = 1'b0;
            @(negedge clk);
        end
    endtask

    task apb_read;
        input [31:0] address;
        output [31:0] data;
        begin
            paddr = address;
            pwdata = 32'b0;
            pstrb = 4'b0;
            pwrite = 1'b0;
            psel = 1'b1;
            penable = 1'b0;
            @(negedge clk);
            penable = 1'b1;
            while (!pready)
                @(negedge clk);
            data = prdata;
            if (pslverr) begin
                $display("FAIL: APB read error at %08h", address);
                failures = failures + 1;
            end
            psel = 1'b0;
            penable = 1'b0;
            @(negedge clk);
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        psel = 1'b0;
        penable = 1'b0;
        pwrite = 1'b0;
        paddr = 32'b0;
        pwdata = 32'b0;
        pstrb = 4'b0;
        failures = 0;
        for (index = 0; index < 16; index = index + 1)
            memory[index] = 32'b0;

        repeat (3) @(negedge clk);
        reset_n = 1'b1;
        repeat (2) @(negedge clk);

        apb_write(32'h0000_0028, 32'hCAFE_BABE, 4'hF);
        apb_read(32'h0000_0028, value);
        check_value(32'hCAFE_BABE, value, "APB-to-AHB write/read");
        apb_write(32'hE000_ED00, 32'h1234_5678, 4'h3);
        apb_read(32'hE000_ED00, value);
        check_value(32'h1234_5678, value, "APB-to-AHB high address");

        if (failures == 0)
            $display("PASS: m3_apb_to_ahb_lite");
        else
            $display("FAIL: m3_apb_to_ahb_lite (%0d failures)", failures);
        $finish;
    end
endmodule
