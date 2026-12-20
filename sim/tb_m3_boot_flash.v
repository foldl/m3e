`timescale 1ns/1ps

// Execute the checked-in Zynq bootloader on the M3 core. The boot RAM supplies
// the reset vector and boot code; the Flash XIP window returns an application
// vector. A passing run proves the bootloader loads SP/PC from XIP, relocates
// VTOR, applies both enabled and bypassed instruction-cache policies, and
// branches into the flash image.
module tb_m3_boot_flash;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg reset_n = 1'b0;
    reg [15:0] irq = 16'b0;
    reg event_in = 1'b0;

    wire        instr_req;
    wire [31:0] instr_addr;
    wire        instr_ready;
    wire        instr_error;
    wire [31:0] instr_rdata;
    wire        data_req;
    wire        data_we;
    wire [31:0] data_addr;
    wire [31:0] data_wdata;
    wire [3:0]  data_wstrb;
    wire        data_ready;
    wire        data_error;
    wire [31:0] data_rdata;
    wire        sleep;
    wire        lockup;
    wire        fault;

    reg [31:0] boot_mem [0:1023];
    reg [7:0]  ram [0:32767];
    reg [8*260-1:0] bootloader_path;
    integer bootloader_probe;
    initial begin
        if (!$value$plusargs("BOOTLOADER=%s", bootloader_path)) begin
            bootloader_probe = $fopen("bootloader.mem", "r");
            if (bootloader_probe != 0) begin
                $fclose(bootloader_probe);
                bootloader_path = "bootloader.mem";
            end else begin
                bootloader_path = "synth/z7020/src/bootloader.mem";
            end
        end
        $readmemh(bootloader_path, boot_mem);
    end

    reg [31:0] qspi_control_q;
    reg [31:0] qspi_clock_div_q;
    reg [31:0] qspi_command_q;
    reg [31:0] qspi_address_q;
    reg [31:0] qspi_length_q;
    reg [7:0]  tx_fifo_q [0:15];
    reg [4:0]  tx_count_q;
    reg [7:0]  flash_sr1_q;
    reg [7:0]  flash_sr2_q;
    reg [7:0]  rx_data_q;
    reg        qspi_done_q;
    reg        qspi_error_q;
    integer    exit_count;
    integer    wren_count;
    integer    status_write_count;
    reg        four_wire_seen_q;

    reg        vector_sp_seen_q;
    reg        vector_pc_seen_q;
    reg        reached_flash_q;
    reg [31:0] flash_fetch_addr_q;

    reg        instr_ready_q;
    reg        instr_error_q;
    reg [31:0] instr_rdata_q;
    reg        data_ready_q;
    reg        data_error_q;
    reg [31:0] data_rdata_q;
    integer    cycle_count;

    cortex_m3_core dut (
        .clk(clk),
        .reset_n(reset_n),
        .instr_req(instr_req),
        .instr_addr(instr_addr),
        .instr_rdata(instr_rdata),
        .instr_ready(instr_ready),
        .instr_error(instr_error),
        .data_req(data_req),
        .data_we(data_we),
        .data_addr(data_addr),
        .data_wdata(data_wdata),
        .data_wstrb(data_wstrb),
        .data_rdata(data_rdata),
        .data_ready(data_ready),
        .data_error(data_error),
        .irq(irq),
        .event_in(event_in),
        .debug_halt_request(1'b0),
        .debug_resume_request(1'b0),
        .debug_step_request(1'b0),
        .debug_reg_access_valid(1'b0),
        .debug_reg_access_write(1'b0),
        .debug_reg_selector(7'b0),
        .debug_reg_write_data(32'b0),
        .debug_enable(1'b0),
        .debug_trace_enable(1'b0),
        .debug_vector_catch(11'b0),
        .debug_ppb_psel(1'b0),
        .debug_ppb_penable(1'b0),
        .debug_ppb_pwrite(1'b0),
        .debug_ppb_paddr(32'b0),
        .debug_ppb_pwdata(32'b0),
        .debug_ppb_pstrb(4'b0),
        .debug_ppb_pready(),
        .debug_ppb_prdata(),
        .debug_ppb_pslverr(),
        .trace_ready(1'b0),
        .sleep(sleep),
        .lockup(lockup),
        .fault(fault)
    );

    assign instr_ready = instr_ready_q;
    assign instr_error = instr_error_q;
    assign instr_rdata = instr_rdata_q;
    assign data_ready  = data_ready_q;
    assign data_error  = data_error_q;
    assign data_rdata  = data_rdata_q;

    function [31:0] qspi_read_value;
        input [7:0] offset;
        begin
            case (offset)
                8'h00: qspi_read_value = qspi_control_q;
                8'h04: qspi_read_value =
                    {25'b0, qspi_error_q, 4'b0, qspi_done_q, 1'b0};
                8'h08: qspi_read_value = qspi_clock_div_q;
                8'h0C: qspi_read_value = qspi_command_q;
                8'h10: qspi_read_value = qspi_address_q;
                8'h14: qspi_read_value = qspi_length_q;
                8'h1C: qspi_read_value = {24'b0, rx_data_q};
                8'h2C: qspi_read_value = 32'b0;
                default: qspi_read_value = 32'b0;
            endcase
        end
    endfunction

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            instr_ready_q <= 1'b0;
            instr_error_q <= 1'b0;
            instr_rdata_q <= 32'b0;
            data_ready_q  <= 1'b0;
            data_error_q  <= 1'b0;
            data_rdata_q  <= 32'b0;
            qspi_control_q <= 32'b0;
            qspi_clock_div_q <= 32'b0;
            qspi_command_q <= 32'b0;
            qspi_address_q <= 32'b0;
            qspi_length_q <= 32'b0;
            tx_count_q <= 5'b0;
            flash_sr1_q <= 8'h00;
            flash_sr2_q <= 8'h00;
            rx_data_q <= 8'h00;
            qspi_done_q <= 1'b0;
            qspi_error_q <= 1'b0;
            exit_count <= 0;
            wren_count <= 0;
            status_write_count <= 0;
            four_wire_seen_q <= 1'b0;
            vector_sp_seen_q <= 1'b0;
            vector_pc_seen_q <= 1'b0;
            reached_flash_q <= 1'b0;
            flash_fetch_addr_q <= 32'b0;
        end else begin
            instr_ready_q <= 1'b0;
            instr_error_q <= 1'b0;
            data_ready_q  <= 1'b0;
            data_error_q  <= 1'b0;

            if (instr_req && !instr_ready_q && !instr_error_q) begin
                if (instr_addr < 32'h0000_1000) begin
                    instr_rdata_q <= boot_mem[instr_addr[11:2]];
                    instr_ready_q <= 1'b1;
                end else if ((instr_addr >= 32'h0001_0000) &&
                             (instr_addr < 32'h0001_1000)) begin
                    instr_rdata_q <= 32'hBF00_BF00;
                    instr_ready_q <= 1'b1;
                    if (!reached_flash_q) begin
                        reached_flash_q <= 1'b1;
                        flash_fetch_addr_q <= instr_addr;
                    end
                end else begin
                    instr_error_q <= 1'b1;
                end
            end

            if (data_req && !data_ready_q && !data_error_q) begin
                data_ready_q <= 1'b1;
`ifdef BOOT_FLASH_DEBUG
                if (data_addr[31:8] == 24'h4000_00)
                    $display(
                        "QSPI t=%0t we=%b addr=%02h wdata=%08h pc=%08h",
                        $time, data_we, data_addr[7:0], data_wdata,
                        dut.program_counter
                    );
`endif
                if (data_we) begin
                    if (data_addr[31:8] == 24'h4000_00) begin
                        case (data_addr[7:0])
                            8'h00: begin
                                qspi_control_q <= data_wdata;
                                if (data_wdata == 32'h0100_0001)
                                    four_wire_seen_q <= 1'b1;
                            end
                            8'h04: begin
                                if (data_wdata[1])
                                    qspi_done_q <= 1'b0;
                                if (data_wdata[6])
                                    qspi_error_q <= 1'b0;
                            end
                            8'h08: qspi_clock_div_q <= data_wdata;
                            8'h0C: begin
                                if (data_wdata[0]) begin
                                    qspi_command_q <= data_wdata;
                                    qspi_done_q <= 1'b1;
                                    qspi_error_q <= 1'b0;
                                    case (data_wdata[15:8])
                                        8'hFF: begin
                                            if (data_wdata == 32'h002A_FF0D)
                                                exit_count <= exit_count + 1;
                                            else
                                                qspi_error_q <= 1'b1;
                                        end
                                        8'h35: rx_data_q <= flash_sr2_q;
                                        8'h05: rx_data_q <= flash_sr1_q;
                                        8'h01: begin
                                            flash_sr1_q <= tx_fifo_q[0];
                                            flash_sr2_q <= tx_fifo_q[1];
                                            status_write_count <=
                                                status_write_count + 1;
                                        end
                                        default: qspi_error_q <= 1'b1;
                                    endcase
                                    tx_count_q <= 5'b0;
                                end
                            end
                            8'h10: qspi_address_q <= data_wdata;
                            8'h14: qspi_length_q <= data_wdata;
                            8'h18: begin
                                if (tx_count_q < 5'd16) begin
                                    tx_fifo_q[tx_count_q] <= data_wdata[7:0];
                                    tx_count_q <= tx_count_q + 5'd1;
                                end
                            end
                            8'h28: begin
                                if (data_wdata[31] &&
                                    (data_wdata[3:0] == 4'd7))
                                    wren_count <= wren_count + 1;
                                else
                                    qspi_error_q <= 1'b1;
                            end
                            default: begin
                            end
                        endcase
                    end else if ((data_addr >= 32'h2000_0000) &&
                                 (data_addr < 32'h2000_8000)) begin
                        if (data_wstrb[0])
                            ram[data_addr[14:0]] <= data_wdata[7:0];
                        if (data_wstrb[1])
                            ram[data_addr[14:0] + 15'd1] <= data_wdata[15:8];
                        if (data_wstrb[2])
                            ram[data_addr[14:0] + 15'd2] <= data_wdata[23:16];
                        if (data_wstrb[3])
                            ram[data_addr[14:0] + 15'd3] <= data_wdata[31:24];
                    end
                end else begin
                    if (data_addr[31:8] == 24'h4000_00) begin
                        data_rdata_q <= qspi_read_value(data_addr[7:0]);
                    end else if ((data_addr >= 32'h2000_0000) &&
                                 (data_addr < 32'h2000_8000)) begin
                        data_rdata_q <= {
                            ram[data_addr[14:0] + 15'd3],
                            ram[data_addr[14:0] + 15'd2],
                            ram[data_addr[14:0] + 15'd1],
                            ram[data_addr[14:0]]
                        };
                    end else if (data_addr < 32'h0000_1000) begin
                        data_rdata_q <= boot_mem[data_addr[11:2]];
                    end else if (data_addr == 32'h0001_0000) begin
                        data_rdata_q <= 32'h2000_8000;
                        vector_sp_seen_q <= 1'b1;
                    end else if (data_addr == 32'h0001_0004) begin
                        data_rdata_q <= 32'h0001_000D;
                        vector_pc_seen_q <= 1'b1;
                    end else begin
                        data_rdata_q <= 32'b0;
                    end
                end
            end
        end
    end

    initial begin
        cycle_count = 0;
        repeat (5) @(posedge clk);
        reset_n = 1'b1;
        while (!reached_flash_q && (cycle_count < 20000)) begin
            @(posedge clk);
            cycle_count = cycle_count + 1;
        end

        if (!reached_flash_q)
            $fatal(1, "bootloader did not branch into the Flash XIP window");
        if (!vector_sp_seen_q || !vector_pc_seen_q)
            $fatal(1, "bootloader did not load SP and reset PC from Flash");
        if (dut.scs_vtor !== 32'h0001_0000)
            $fatal(1, "bootloader VTOR value was 0x%08X", dut.scs_vtor);
        if (dut.icache_enable !== 1'b1)
            $fatal(1, "bootloader did not enable ICache");
        if (flash_fetch_addr_q !== 32'h0001_000C)
            $fatal(
                1,
                "bootloader branched to unexpected instruction address 0x%08X",
                flash_fetch_addr_q
            );
        if (exit_count != 1)
            $fatal(1, "bootloader retained-mode exit count was %0d", exit_count);
        if (!four_wire_seen_q)
            $fatal(1, "bootloader did not select single-lane SPI for status setup");
        if (wren_count != 1 || status_write_count != 1)
            $fatal(
                1,
                "bootloader QE sequence WREN=%0d status_writes=%0d",
                wren_count,
                status_write_count
            );
        if (flash_sr2_q[1] !== 1'b1)
            $fatal(1, "bootloader did not leave SR2.QE set");

        // Simulate a DAP replacement of the I-cache policy word, then reset
        // again. The bootloader must clear CCR.IC and still enter Flash.
        @(negedge clk);
        reset_n = 1'b0;
        boot_mem[1022] = 32'd0;
        repeat (5) @(posedge clk);
        reset_n = 1'b1;
        cycle_count = 0;
        while (!reached_flash_q && (cycle_count < 20000)) begin
            @(posedge clk);
            cycle_count = cycle_count + 1;
        end

        if (!reached_flash_q)
            $fatal(1, "bootloader did not enter Flash with ICache bypassed");
        if (dut.icache_enable !== 1'b0)
            $fatal(1, "bootloader did not bypass ICache");
        if (dut.scs_vtor !== 32'h0001_0000)
            $fatal(
                1,
                "bootloader VTOR after cache bypass was 0x%08X",
                dut.scs_vtor
            );

        $display(
            "PASS: bootloader prepares Flash, applies ICache policy, and enters Flash"
        );
        $finish;
    end
endmodule
