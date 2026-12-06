`timescale 1ns/1ps

module tb_m3_mpu;
    reg clk;
    reg reset_n;
    reg write_enable;
    reg [5:0] register_offset;
    reg [31:0] write_data;
    reg [3:0] write_strobes;
    wire [31:0] read_data;
    reg privileged;
    reg high_priority_handler;
    reg instruction_access;
    reg [31:0] instruction_address;
    wire instruction_allowed;
    wire instruction_fault;
    wire instruction_cacheable;
    reg data_access;
    reg data_write;
    reg [31:0] data_address;
    wire data_allowed;
    wire data_fault;
    wire data_cacheable;
    wire data_bufferable;
    wire data_shareable;
    wire [2:0] data_tex;

    integer failures;
    reg [31:0] read_value;

    m3_mpu dut (
        .clk(clk),
        .reset_n(reset_n),
        .write_enable(write_enable),
        .register_offset(register_offset),
        .write_data(write_data),
        .write_strobes(write_strobes),
        .read_data(read_data),
        .privileged(privileged),
        .high_priority_handler(high_priority_handler),
        .instruction_access(instruction_access),
        .instruction_address(instruction_address),
        .instruction_allowed(instruction_allowed),
        .instruction_fault(instruction_fault),
        .instruction_cacheable(instruction_cacheable),
        .data_access(data_access),
        .data_write(data_write),
        .data_address(data_address),
        .data_allowed(data_allowed),
        .data_fault(data_fault),
        .data_cacheable(data_cacheable),
        .data_bufferable(data_bufferable),
        .data_shareable(data_shareable),
        .data_tex(data_tex)
    );

    always #5 clk = ~clk;

    task mpu_write;
        input [5:0] offset;
        input [31:0] value;
        input [3:0] strobes;
        begin
            @(negedge clk);
            write_enable = 1'b1;
            register_offset = offset;
            write_data = value;
            write_strobes = strobes;
            @(negedge clk);
            write_enable = 1'b0;
            write_strobes = 4'b0;
        end
    endtask

    task mpu_read;
        input [5:0] offset;
        output [31:0] value;
        begin
            register_offset = offset;
            #1 value = read_data;
        end
    endtask

    task configure_region;
        input [2:0] region;
        input [31:0] base;
        input [31:0] attributes;
        begin
            mpu_write(6'h08, {29'b0, region}, 4'hF);
            mpu_write(6'h0C, base, 4'hF);
            mpu_write(6'h10, attributes, 4'hF);
        end
    endtask

    task check_bit;
        input expected;
        input actual;
        input [255:0] label;
        begin
            if (expected !== actual) begin
                $display("FAIL: %0s expected=%b actual=%b",
                         label, expected, actual);
                failures = failures + 1;
            end
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_n = 1'b0;
        write_enable = 1'b0;
        register_offset = 6'b0;
        write_data = 32'b0;
        write_strobes = 4'b0;
        privileged = 1'b1;
        high_priority_handler = 1'b0;
        instruction_access = 1'b0;
        instruction_address = 32'b0;
        data_access = 1'b0;
        data_write = 1'b0;
        data_address = 32'b0;
        failures = 0;

        repeat (2) @(negedge clk);
        reset_n = 1'b1;

        mpu_read(6'h00, read_value);
        if (read_value !== 32'h0000_0800) begin
            $display("FAIL: MPU_TYPE=%08h", read_value);
            failures = failures + 1;
        end

        // MPU disabled uses the ARMv7-M default memory map.
        instruction_access = 1'b1;
        instruction_address = 32'h0000_0100;
        #1;
        check_bit(1'b0, instruction_fault, "default Code execution");
        check_bit(1'b1, instruction_cacheable, "default Code cacheable");
        instruction_address = 32'hE010_0000;
        #1 check_bit(1'b1, instruction_fault,
                     "default System-region XN fault");
        instruction_address = 32'h0000_0100;

        data_access = 1'b1;
        data_address = 32'h4000_0000;
        #1 check_bit(1'b0, data_cacheable, "default Device noncacheable");
        data_address = 32'h2000_0000;
        #1;
        check_bit(1'b1, data_cacheable, "default SRAM cacheable");
        check_bit(1'b1, data_bufferable, "default SRAM bufferable");

        mpu_write(6'h04, 32'h0000_0001, 4'hF);
        configure_region(3'd0, 32'h0000_0000, 32'h0302_0017);
        instruction_address = 32'h0000_0100;
        data_access = 1'b1;
        data_address = 32'h0000_0200;
        data_write = 1'b1;
        #1;
        check_bit(1'b1, instruction_allowed, "normal instruction allowed");
        check_bit(1'b1, data_allowed, "normal data write allowed");
        check_bit(1'b1, data_cacheable, "normal data cacheable");

        // Region 1 overlaps region 0 and has higher priority. It is XN and
        // has no data permissions.
        configure_region(3'd1, 32'h0000_1000, 32'h8000_000F);
        instruction_address = 32'h0000_1040;
        data_address = 32'h0000_1040;
        #1;
        check_bit(1'b1, instruction_fault, "higher region XN fault");
        check_bit(1'b1, data_fault, "higher region AP fault");

        // Privileged read/write, user no access.
        configure_region(3'd2, 32'h0000_2000, 32'h0100_000F);
        data_address = 32'h0000_2040;
        privileged = 1'b0;
        #1 check_bit(1'b1, data_fault, "user access denied");
        privileged = 1'b1;
        #1 check_bit(1'b0, data_fault, "privileged access allowed");

        // Disable sub-region 1 of a 512-byte region.
        mpu_write(6'h04, 32'h0000_0000, 4'hF);
        configure_region(3'd3, 32'h0000_3000, 32'h0300_0211);
        mpu_write(6'h04, 32'h0000_0001, 4'hF);
        privileged = 1'b0;
        data_address = 32'h0000_3040;
        #1 check_bit(1'b1, data_fault, "SRD disabled subregion");
        data_address = 32'h0000_3000;
        #1 check_bit(1'b1, data_allowed, "SRD lowest enabled subregion");

        // Instruction SRD matching must use the instruction address's
        // subregion. The disabled subregion falls back to the privileged
        // default map, which permits execution in this test.
        mpu_write(6'h04, 32'h0000_0005, 4'hF);
        configure_region(3'd4, 32'h0000_5000, 32'h1300_0211);
        privileged = 1'b1;
        instruction_address = 32'h0000_5000;
        #1 check_bit(1'b1, instruction_fault,
                     "instruction SRD enabled subregion fault");
        instruction_address = 32'h0000_5040;
        #1 check_bit(1'b0, instruction_fault,
                     "instruction SRD disabled background fallback");

        // SIZE=31 describes a 4 GiB region and must not overflow the mask
        // calculation. Region 7 has priority over every earlier region.
        configure_region(3'd7, 32'h0000_0000, 32'h1000_003F);
        instruction_address = 32'hFFFF_F000;
        #1 check_bit(1'b1, instruction_fault,
                     "4 GiB execute-never region");
        if (instruction_fault !== 1'b1)
            $display("INFO: 4GiB attr=%08h active=%b hit=%b ifattr=%08h allowed=%b access=%b mask=%08h field=%0d",
                     dut.attr_q[7], dut.enable_q, dut.instruction_hit,
                     dut.instruction_attr, dut.instruction_allowed,
                     instruction_access, dut.region_mask,
                     dut.region_size_field);
        mpu_write(6'h08, 32'h0000_0007, 4'hF);
        mpu_write(6'h10, 32'h0000_0000, 4'hF);

        // Alias 1 RBAR/RASR program and read back region 0.
        privileged = 1'b1;
        mpu_write(6'h14, 32'h0000_4000, 4'hF);
        mpu_write(6'h18, 32'h0300_0017, 4'hF);
        mpu_read(6'h14, read_value);
        if (read_value[31:5] !== 27'h000_0200) begin
            $display("FAIL: MPU RBAR alias readback=%08h base0=%08h",
                     read_value, dut.base_q[0]);
            failures = failures + 1;
        end
        mpu_read(6'h18, read_value);
        if (read_value !== 32'h0300_0017) begin
            $display("FAIL: MPU RASR alias readback=%08h", read_value);
            failures = failures + 1;
        end

        if (failures == 0)
            $display("PASS: m3_mpu");
        else
            $display("FAIL: m3_mpu (%0d failures)", failures);
        $finish;
    end
endmodule

