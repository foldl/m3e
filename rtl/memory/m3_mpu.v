`timescale 1ns/1ps

// Eight-region ARMv7-M Protected Memory System Architecture (PMSAv7) MPU.
//
// Register offsets are relative to the MPU base at 0xE000ED90. The checker is
// combinational so a cache or bus wrapper can reject an access before issuing
// any memory transaction.
module m3_mpu (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        write_enable,
    input  wire [5:0]  register_offset,
    input  wire [31:0] write_data,
    input  wire [3:0]  write_strobes,
    output reg  [31:0] read_data,

    input  wire        privileged,
    input  wire        high_priority_handler,

    input  wire        instruction_access,
    input  wire [31:0] instruction_address,
    output wire        instruction_allowed,
    output wire        instruction_fault,
    output wire        instruction_cacheable,

    input  wire        data_access,
    input  wire        data_write,
    input  wire [31:0] data_address,
    output wire        data_allowed,
    output wire        data_fault,
    output wire        data_cacheable,
    output wire        data_bufferable,
    output wire        data_shareable,
    output wire [2:0]  data_tex
);
    localparam integer REGION_COUNT = 8;

    reg [31:0] base_q [0:REGION_COUNT-1];
    reg [31:0] attr_q [0:REGION_COUNT-1];
    reg [2:0]  region_number_q;
    reg        enable_q;
    reg        privdefena_q;
    reg        hfnmiena_q;

    reg        instruction_hit;
    reg        data_hit;
    reg [31:0] instruction_attr;
    reg [31:0] data_attr;
    reg        instruction_allowed_q;
    reg        data_allowed_q;
    reg [31:0] region_mask;
    reg [31:0] instruction_relative_address;
    reg [31:0] data_relative_address;
    reg [31:0] instruction_subregion_value;
    reg [31:0] data_subregion_value;
    reg [4:0]  region_size_field;
    reg [2:0]  instruction_subregion_index;
    reg [2:0]  data_subregion_index;
    integer check_region_index;
    integer reset_region_index;

    wire mpu_active =
        enable_q && !(high_priority_handler && !hfnmiena_q);

    function [31:0] merge_bytes;
        input [31:0] old_value;
        input [31:0] new_value;
        input [3:0] strobes;
        begin
            merge_bytes = old_value;
            if (strobes[0]) merge_bytes[7:0]   = new_value[7:0];
            if (strobes[1]) merge_bytes[15:8]  = new_value[15:8];
            if (strobes[2]) merge_bytes[23:16] = new_value[23:16];
            if (strobes[3]) merge_bytes[31:24] = new_value[31:24];
        end
    endfunction

    function read_permitted;
        input [2:0] ap;
        input       priv;
        begin
            case (ap)
                3'b000, 3'b100: read_permitted = 1'b0;
                3'b001: read_permitted = priv;
                default: read_permitted = 1'b1;
            endcase
        end
    endfunction

    function write_permitted;
        input [2:0] ap;
        input       priv;
        begin
            case (ap)
                3'b001, 3'b010, 3'b011: write_permitted = priv || (ap == 3'b011);
                default: write_permitted = 1'b0;
            endcase
        end
    endfunction

    function [31:0] region_size_mask;
        input [4:0] size_field;
        begin
            // SIZE=31 encodes a 4 GiB region. It cannot be represented by a
            // 32-bit power-of-two expression, so handle it explicitly.
            if (size_field == 5'd31)
                region_size_mask = 32'hFFFF_FFFF;
            else
                region_size_mask =
                    ~((32'd1 << (size_field + 1'b1)) - 32'd1);
        end
    endfunction

    function [31:0] default_memory_attributes;
        input [31:0] address;
        begin
            // ARMv7-M default map: Normal WT, Normal WB-WA, or Device/System.
            // XN is bit[28], S bit[18], C bit[17], B bit[16].
            case (address[31:29])
                3'b000: default_memory_attributes = 32'h0002_0000; // Code WT
                3'b001: default_memory_attributes = 32'h0003_0000; // SRAM WB
                3'b010: default_memory_attributes = 32'h1000_0000; // Device
                3'b011: default_memory_attributes = 32'h0003_0000; // RAM WB
                3'b100: default_memory_attributes = 32'h0002_0000; // RAM WT
                3'b101: default_memory_attributes = 32'h1004_0000; // Shared device
                3'b110: default_memory_attributes = 32'h1000_0000; // Device
                default: default_memory_attributes = 32'h1004_0000; // System
            endcase
        end
    endfunction

    // Use explicit array-element sensitivities.  Icarus warns when @*
    // subscribes to every word of an unpacked stored array, and the complete
    // list also documents every register that can affect the read data.
    always @(
        register_offset or region_number_q or
        base_q[0] or base_q[1] or base_q[2] or base_q[3] or
        base_q[4] or base_q[5] or base_q[6] or base_q[7] or
        attr_q[0] or attr_q[1] or attr_q[2] or attr_q[3] or
        attr_q[4] or attr_q[5] or attr_q[6] or attr_q[7] or
        hfnmiena_q or privdefena_q or enable_q
    ) begin
        case (register_offset)
            6'h00: read_data = 32'h0000_0800; // MPU_TYPE, eight regions
            6'h04: read_data = {29'b0, hfnmiena_q,
                                privdefena_q, enable_q};
            6'h08: read_data = {29'b0, region_number_q};
            6'h0C: read_data = {base_q[region_number_q][31:5], 1'b0,
                                1'b0, region_number_q};
            6'h10: read_data = attr_q[region_number_q];
            6'h14: read_data = {base_q[0][31:5], 1'b0, 4'd0};
            6'h18: read_data = attr_q[0];
            6'h1C: read_data = {base_q[1][31:5], 1'b0, 4'd1};
            6'h20: read_data = attr_q[1];
            6'h24: read_data = {base_q[2][31:5], 1'b0, 4'd2};
            6'h28: read_data = attr_q[2];
            default: read_data = 32'b0;
        endcase
    end

    // Select the highest-numbered matching region. Region 7 therefore
    // overrides region 6, down through region 0.
    // Each region is evaluated in priority order, so all stored region fields
    // are intentional inputs to this checker.
    always @(
        instruction_address or data_address or
        base_q[0] or base_q[1] or base_q[2] or base_q[3] or
        base_q[4] or base_q[5] or base_q[6] or base_q[7] or
        attr_q[0] or attr_q[1] or attr_q[2] or attr_q[3] or
        attr_q[4] or attr_q[5] or attr_q[6] or attr_q[7]
    ) begin
        instruction_hit = 1'b0;
        data_hit = 1'b0;
        instruction_relative_address = 32'b0;
        data_relative_address = 32'b0;
        instruction_subregion_value = 32'b0;
        data_subregion_value = 32'b0;
        instruction_subregion_index = 3'b0;
        data_subregion_index = 3'b0;
        instruction_attr = default_memory_attributes(instruction_address);
        data_attr = default_memory_attributes(data_address);

        for (check_region_index = 0;
             check_region_index < REGION_COUNT;
             check_region_index = check_region_index + 1) begin
            region_size_field = attr_q[check_region_index][5:1];
            region_mask = region_size_mask(region_size_field);

            if (attr_q[check_region_index][0] &&
                (region_size_field >= 5'd4) &&
                ((region_size_field == 5'd31) ||
                 ((instruction_address & region_mask) ==
                  (base_q[check_region_index] & region_mask)))) begin
                instruction_relative_address =
                    instruction_address - base_q[check_region_index];
                if (region_size_field >= 5'd7) begin
                    instruction_subregion_value =
                        instruction_relative_address >>
                        (region_size_field - 5'd2);
                    instruction_subregion_index =
                        instruction_subregion_value[2:0];
                end
                if ((region_size_field < 5'd7) ||
                    !attr_q[check_region_index][
                        8 + instruction_subregion_index]) begin
                    instruction_hit = 1'b1;
                    instruction_attr = attr_q[check_region_index];
                end
            end

            if (attr_q[check_region_index][0] &&
                (region_size_field >= 5'd4) &&
                ((region_size_field == 5'd31) ||
                 ((data_address & region_mask) ==
                  (base_q[check_region_index] & region_mask)))) begin
                data_relative_address =
                    data_address - base_q[check_region_index];
                if (region_size_field >= 5'd7) begin
                    data_subregion_value = data_relative_address >>
                                           (region_size_field - 5'd2);
                    data_subregion_index = data_subregion_value[2:0];
                end
                if ((region_size_field < 5'd7) ||
                    !attr_q[check_region_index][
                        8 + data_subregion_index]) begin
                    data_hit = 1'b1;
                    data_attr = attr_q[check_region_index];
                end
            end
        end
    end

    always @(
        instruction_hit or data_hit or
        instruction_attr or data_attr or
        enable_q or hfnmiena_q or privdefena_q or mpu_active or
        high_priority_handler or privileged or data_write
    ) begin
        if (!mpu_active) begin
            instruction_allowed_q = !instruction_attr[28];
            data_allowed_q = 1'b1;
        end else if (instruction_hit) begin
            instruction_allowed_q =
                !instruction_attr[28] &&
                read_permitted(instruction_attr[26:24], privileged);
        end else begin
            instruction_allowed_q =
                privdefena_q && privileged && !instruction_attr[28];
        end

        if (!mpu_active) begin
            data_allowed_q = 1'b1;
        end else if (data_hit) begin
            data_allowed_q = data_write
                           ? write_permitted(data_attr[26:24], privileged)
                           : read_permitted(data_attr[26:24], privileged);
        end else begin
            data_allowed_q = privdefena_q && privileged;
        end
    end

    assign instruction_allowed = instruction_allowed_q;
    assign instruction_fault = instruction_access && !instruction_allowed_q;
    assign instruction_cacheable = instruction_attr[17];
    assign data_allowed = data_allowed_q;
    assign data_fault = data_access && !data_allowed_q;
    assign data_cacheable = data_attr[17];
    assign data_bufferable = data_attr[16];
    assign data_shareable = data_attr[18];
    assign data_tex = mpu_active ? data_attr[21:19] : 3'b000;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            region_number_q <= 3'b0;
            enable_q       <= 1'b0;
            privdefena_q   <= 1'b0;
            hfnmiena_q     <= 1'b0;
            for (reset_region_index = 0;
                 reset_region_index < REGION_COUNT;
                 reset_region_index = reset_region_index + 1) begin
                base_q[reset_region_index] <= 32'b0;
                attr_q[reset_region_index] <= 32'b0;
            end
        end else if (write_enable) begin
            case (register_offset)
                6'h04: begin
                    if (write_strobes[0]) begin
                        enable_q     <= write_data[0];
                        hfnmiena_q   <= write_data[1];
                        privdefena_q <= write_data[2];
                    end
                end
                6'h08: begin
                    if (write_strobes[0])
                        region_number_q <= write_data[2:0];
                end
                6'h0C: begin
                    if (write_data[4])
                        region_number_q <= write_data[2:0];
                    base_q[write_data[4] ? write_data[2:0] :
                           region_number_q] <=
                        merge_bytes(base_q[write_data[4] ? write_data[2:0] :
                                            region_number_q],
                                    write_data, write_strobes) & 32'hFFFF_FFE0;
                end
                6'h10: begin
                    attr_q[region_number_q] <=
                        merge_bytes(attr_q[region_number_q],
                                    write_data, write_strobes) & 32'h173F_FF3F;
                end
                6'h14: base_q[0] <= merge_bytes(base_q[0], write_data,
                                                write_strobes) & 32'hFFFF_FFE0;
                6'h18: attr_q[0] <= merge_bytes(attr_q[0], write_data,
                                                write_strobes) & 32'h173F_FF3F;
                6'h1C: base_q[1] <= merge_bytes(base_q[1], write_data,
                                                write_strobes) & 32'hFFFF_FFE0;
                6'h20: attr_q[1] <= merge_bytes(attr_q[1], write_data,
                                                write_strobes) & 32'h173F_FF3F;
                6'h24: base_q[2] <= merge_bytes(base_q[2], write_data,
                                                write_strobes) & 32'hFFFF_FFE0;
                6'h28: attr_q[2] <= merge_bytes(attr_q[2], write_data,
                                                write_strobes) & 32'h173F_FF3F;
                default: begin
                end
            endcase
        end
    end
endmodule

