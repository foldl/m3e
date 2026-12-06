`timescale 1ns/1ps

// Educational ARMv7-M Data Watchpoint and Trace unit.
//
// Four comparators support instruction-PC matching, data-address matching,
// masked ranges, cycle-count matching on comparator zero, and compact trace
// events. This is an implementation-defined subset of the architectural DWT.
module m3_dwt (
    input  wire        clk,
    input  wire        reset_n,

    input  wire        write_enable,
    input  wire        read_enable,
    input  wire [11:0] register_offset,
    input  wire [31:0] write_data,
    input  wire [3:0]  write_strobes,
    output reg  [31:0] read_data,

    input  wire        core_running,
    input  wire        core_halted,
    input  wire        instruction_retire,
    input  wire [31:0] instruction_pc,
    input  wire        data_access,
    input  wire        data_write,
    input  wire [31:0] data_address,
    input  wire [1:0]  data_size,
    input  wire [31:0] data_value,

    output reg         watchpoint_request,
    output reg  [31:0] watchpoint_pc,
    output reg         event_valid,
    output reg  [2:0]  event_kind,
    output reg  [31:0] event_pc,
    output reg  [31:0] event_address,
    output reg  [31:0] event_data
);
    localparam integer COMPARATOR_COUNT = 4;

    localparam [2:0] DWT_EVENT_PC       = 3'd1;
    localparam [2:0] DWT_EVENT_DATA     = 3'd2;
    localparam [2:0] DWT_EVENT_PC_DATA  = 3'd3;
    localparam [2:0] DWT_EVENT_WATCH    = 3'd4;
    localparam [2:0] DWT_EVENT_MATCH    = 3'd5;

    reg [31:0] control_q;
    reg [31:0] cycle_count_q;
    reg [31:0] cpi_count_q;
    reg [31:0] exception_count_q;
    reg [31:0] sleep_count_q;
    reg [31:0] lsu_count_q;
    reg [31:0] fold_count_q;
    reg [31:0] pc_sample_q;
    reg [31:0] comparator_q [0:COMPARATOR_COUNT-1];
    reg [3:0]  mask_q [0:COMPARATOR_COUNT-1];
    reg [31:0] function_q [0:COMPARATOR_COUNT-1];
    reg [3:0]  matched_q;

    integer check_index;
    integer read_index;
    reg match_found;
    reg [1:0] match_index;
    reg [31:0] address_mask;
    reg candidate_watch;
    reg candidate_event;
    reg [2:0] candidate_kind;

    function [31:0] low_bit_mask;
        input [3:0] count;
        begin
            if (count == 4'd0)
                low_bit_mask = 32'b0;
            else
                low_bit_mask = (32'd1 << count) - 32'd1;
        end
    endfunction

    function [11:0] comparator_offset;
        input integer index;
        begin
            comparator_offset = 12'h020 + (index * 12'h010);
        end
    endfunction

    wire [31:0] control_read_value = {
        COMPARATOR_COUNT[3:0] - 4'd1, // NUMCOMP
        1'b0,             // NOTRCPKT
        1'b0,             // NOEXTTRIG
        1'b0,             // NOCYCCNT
        1'b1,             // NOPRFCNT: counters are storage-only
        1'b0,             // reserved
        control_q[22:16],
        3'b000,           // reserved
        control_q[12],    // PCSAMPLENA
        control_q[11:10], // SYNCTAP
        control_q[9],     // CYCTAP
        control_q[8:5],   // POSTINIT
        control_q[4:1],   // POSTPRESET
        control_q[0]      // CYCCNTENA
    };

    function [31:0] function_read_value;
        input integer index;
        begin
            function_read_value = function_q[index] & 32'h013F_FFBF;
            if (matched_q[index])
                function_read_value[24] = 1'b1;
        end
    endfunction

    always @(
        register_offset or control_q or control_read_value or cycle_count_q or
        cpi_count_q or exception_count_q or sleep_count_q or
        lsu_count_q or fold_count_q or pc_sample_q or core_halted or
        comparator_q[0] or comparator_q[1] or
        comparator_q[2] or comparator_q[3] or
        mask_q[0] or mask_q[1] or mask_q[2] or mask_q[3] or
        matched_q
    ) begin
        read_data = 32'b0;
        if (register_offset == 12'h000)
            read_data = control_read_value;
        else if (register_offset == 12'h004)
            read_data = cycle_count_q;
        else if (register_offset == 12'h008)
            read_data = cpi_count_q;
        else if (register_offset == 12'h00C)
            read_data = exception_count_q;
        else if (register_offset == 12'h010)
            read_data = sleep_count_q;
        else if (register_offset == 12'h014)
            read_data = lsu_count_q;
        else if (register_offset == 12'h018)
            read_data = fold_count_q;
        else if (register_offset == 12'h01C)
            read_data = core_halted ? 32'hFFFF_FFFF : pc_sample_q;
        else begin
            for (read_index = 0;
                 read_index < COMPARATOR_COUNT;
                 read_index = read_index + 1) begin
                if (register_offset == comparator_offset(read_index))
                    read_data = comparator_q[read_index];
                if (register_offset == comparator_offset(read_index) + 4)
                    read_data = {28'b0, mask_q[read_index]};
                if (register_offset == comparator_offset(read_index) + 8)
                    read_data = function_read_value(read_index);
            end
        end
    end

    // Comparator event decode. The lowest-numbered matching comparator wins
    // for the compact single-packet trace output.
    always @(
        core_halted or instruction_retire or instruction_pc or
        data_access or data_write or data_address or data_value or
        cycle_count_q or control_q or
        comparator_q[0] or comparator_q[1] or
        comparator_q[2] or comparator_q[3] or
        mask_q[0] or mask_q[1] or mask_q[2] or mask_q[3] or
        function_q[0] or function_q[1] or
        function_q[2] or function_q[3]
    ) begin
        watchpoint_request = 1'b0;
        watchpoint_pc = instruction_pc;
        event_valid = 1'b0;
        event_kind = 3'b0;
        event_pc = instruction_pc;
        event_address = data_address;
        event_data = data_value;
        match_found = 1'b0;
        match_index = 2'b0;

        for (check_index = 0;
             check_index < COMPARATOR_COUNT;
             check_index = check_index + 1) begin
            address_mask = low_bit_mask(mask_q[check_index]);
            candidate_watch = 1'b0;
            candidate_event = 1'b0;
            candidate_kind = 3'b0;

            if (!match_found && function_q[check_index][3:0] != 4'b0000) begin
                if ((check_index == 0) && function_q[0][7] &&
                    (function_q[0][3:0] == 4'b0100) &&
                    !core_halted && (cycle_count_q == comparator_q[0])) begin
                    candidate_watch = 1'b1;
                end else if ((function_q[check_index][3:0] == 4'b0100) &&
                             instruction_retire && !core_halted &&
                             ((instruction_pc & ~address_mask) ==
                              (comparator_q[check_index] & ~address_mask))) begin
                    candidate_watch = 1'b1;
                end else if ((function_q[check_index][3:0] == 4'b1000) &&
                             instruction_retire && !core_halted &&
                             ((instruction_pc & ~address_mask) ==
                              (comparator_q[check_index] & ~address_mask))) begin
                    candidate_event = 1'b1;
                    candidate_kind = DWT_EVENT_MATCH;
                end else if (data_access &&
                             ((data_address & ~address_mask) ==
                              (comparator_q[check_index] & ~address_mask))) begin
                    case (function_q[check_index][3:0])
                        4'b0001: begin
                            candidate_event = 1'b1;
                            candidate_kind = DWT_EVENT_PC;
                        end
                        4'b0010: begin
                            candidate_event = 1'b1;
                            candidate_kind = DWT_EVENT_DATA;
                        end
                        4'b0011, 4'b1110, 4'b1111: begin
                            candidate_event = 1'b1;
                            candidate_kind = DWT_EVENT_PC_DATA;
                        end
                        4'b0101: if (!data_write) begin
                            candidate_watch = 1'b1;
                        end
                        4'b0110: if (data_write) begin
                            candidate_watch = 1'b1;
                        end
                        4'b0111: begin
                            candidate_watch = 1'b1;
                        end
                        4'b1001, 4'b1010, 4'b1011: begin
                            candidate_event = 1'b1;
                            candidate_kind = DWT_EVENT_MATCH;
                        end
                        4'b1100, 4'b1101: begin
                            candidate_event = 1'b1;
                            candidate_kind = DWT_EVENT_DATA;
                        end
                        default: begin end
                    endcase
                end

                if (candidate_watch || candidate_event) begin
                    match_found = 1'b1;
                    match_index = check_index[1:0];
                    watchpoint_request = candidate_watch;
                    event_valid = candidate_event;
                    event_kind = candidate_kind;
                end
            end
        end
    end

    // A read of DWT_FUNCTIONn clears its MATCHED bit.
    wire function_read =
        read_enable &&
        (((register_offset >= 12'h028) && (register_offset < 12'h030)) ||
         ((register_offset >= 12'h038) && (register_offset < 12'h040)) ||
         ((register_offset >= 12'h048) && (register_offset < 12'h050)) ||
         ((register_offset >= 12'h058) && (register_offset < 12'h060)));

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            control_q        <= 32'b0;
            cycle_count_q    <= 32'b0;
            cpi_count_q      <= 32'b0;
            exception_count_q <= 32'b0;
            sleep_count_q    <= 32'b0;
            lsu_count_q      <= 32'b0;
            fold_count_q     <= 32'b0;
            pc_sample_q      <= 32'b0;
            matched_q        <= 4'b0;
            for (check_index = 0;
                 check_index < COMPARATOR_COUNT;
                 check_index = check_index + 1) begin
                comparator_q[check_index] <= 32'b0;
                mask_q[check_index]       <= 4'b0;
                function_q[check_index]   <= 32'b0;
            end
        end else begin
            if (control_q[0] && core_running)
                cycle_count_q <= cycle_count_q + 32'd1;
            if (instruction_retire)
                pc_sample_q <= instruction_pc;

            if (function_read) begin
                if ((register_offset >= 12'h028) &&
                    (register_offset < 12'h030))
                    matched_q[0] <= 1'b0;
                if ((register_offset >= 12'h038) &&
                    (register_offset < 12'h040))
                    matched_q[1] <= 1'b0;
                if ((register_offset >= 12'h048) &&
                    (register_offset < 12'h050))
                    matched_q[2] <= 1'b0;
                if ((register_offset >= 12'h058) &&
                    (register_offset < 12'h060))
                    matched_q[3] <= 1'b0;
            end
            if (watchpoint_request || event_valid)
                matched_q[match_index] <= 1'b1;

            if (write_enable) begin
                case (register_offset)
                    12'h000: begin
                        if (write_strobes[0]) begin
                            control_q[0]  <= write_data[0];
                            control_q[1]  <= write_data[1];
                            control_q[2]  <= write_data[2];
                            control_q[3]  <= write_data[3];
                            control_q[4]  <= write_data[4];
                            control_q[5]  <= write_data[5];
                            control_q[6]  <= write_data[6];
                            control_q[7]  <= write_data[7];
                        end
                        if (write_strobes[1]) begin
                            control_q[8]  <= write_data[8];
                            control_q[9]  <= write_data[9];
                            control_q[10] <= write_data[10];
                            control_q[11] <= write_data[11];
                            control_q[12] <= write_data[12];
                            control_q[13] <= write_data[13];
                            control_q[14] <= write_data[14];
                            control_q[15] <= write_data[15];
                        end
                        if (write_strobes[2])
                            control_q[22:16] <= write_data[22:16];
                    end
                    12'h004: cycle_count_q <= write_data;
                    12'h008: cpi_count_q <= write_data;
                    12'h00C: exception_count_q <= write_data;
                    12'h010: sleep_count_q <= write_data;
                    12'h014: lsu_count_q <= write_data;
                    12'h018: fold_count_q <= write_data;
                    12'h020: comparator_q[0] <= write_data;
                    12'h024: mask_q[0] <= write_data[3:0];
                    12'h028: function_q[0] <= write_data;
                    12'h030: comparator_q[1] <= write_data;
                    12'h034: mask_q[1] <= write_data[3:0];
                    12'h038: function_q[1] <= write_data;
                    12'h040: comparator_q[2] <= write_data;
                    12'h044: mask_q[2] <= write_data[3:0];
                    12'h048: function_q[2] <= write_data;
                    12'h050: comparator_q[3] <= write_data;
                    12'h054: mask_q[3] <= write_data[3:0];
                    12'h058: function_q[3] <= write_data;
                    default: begin end
                endcase
            end
        end
    end
endmodule
