`timescale 1ns/1ps

// Read-only CoreSight discovery window for the M3E debug APB.
//
// The block provides:
// - a 4 KiB ROM table at 0xE00F_F000;
// - CoreSight component IDs for the SCS at 0xE000_E000;
// - component IDs for DWT and FPB in their architectural 4 KiB windows.
//
// The ROM table advertises the SCS first so a generic Cortex-M debugger can
// discover the CPU without a device-specific target description.
(* keep_hierarchy = "yes" *)
module m3_debug_rom (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        psel,
    input  wire        penable,
    input  wire        pwrite,
    input  wire [31:0] paddr,
    input  wire [3:0]  pstrb,
    output reg         pready,
    output reg  [31:0] prdata,
    output reg         pslverr
);
    wire access = psel && penable;
    wire [11:0] page_offset = paddr[11:0];
    wire rom_page = (paddr[31:12] == 20'hE00FF);
    wire scs_page = (paddr[31:12] == 20'hE000E);
    wire dwt_page = (paddr[31:12] == 20'hE0001);
    wire fpb_page = (paddr[31:12] == 20'hE0002);

    wire id_window =
        (page_offset >= 12'hFD0);
    wire rom_entry_window =
        rom_page && (page_offset < 12'hF00);
    wire rom_memtype_window =
        rom_page && (page_offset == 12'hFCC);

    function [31:0] component_id_read;
        input [3:0] component_class;
        input [11:0] part;
        input [11:0] offset;
        begin
            case (offset)
                12'hFD0: component_id_read = 32'h0000_0004;
                12'hFD4: component_id_read = 32'h0000_0000;
                12'hFD8: component_id_read = 32'h0000_0000;
                12'hFDC: component_id_read = 32'h0000_0000;
                12'hFE0: component_id_read = {20'b0, part[7:0]};
                12'hFE4: component_id_read =
                    {24'b0, 4'hB, part[11:8]};
                12'hFE8: component_id_read = 32'h0000_000B;
                12'hFEC: component_id_read = 32'h0000_0000;
                12'hFF0: component_id_read = 32'h0000_000D;
                12'hFF4: component_id_read =
                    {24'b0, component_class, 4'b0};
                12'hFF8: component_id_read = 32'h0000_0005;
                12'hFFC: component_id_read = 32'h0000_00B1;
                default: component_id_read = 32'b0;
            endcase
        end
    endfunction

    function [31:0] rom_read;
        input [11:0] offset;
        begin
            case (offset)
                12'h000: rom_read = 32'hFFF0_F003;
                12'h004: rom_read = 32'hFFF0_2003;
                12'h008: rom_read = 32'hFFF0_3003;
                12'h00C: rom_read = 32'hFFF0_1002;
                12'h010: rom_read = 32'hFFF4_1002;
                12'h014: rom_read = 32'hFFF4_2002;
                12'h018: rom_read = 32'h0000_0000;
                12'hFCC: rom_read = 32'h0000_0001;
                default: rom_read =
                    component_id_read(4'h1, 12'h000, offset);
            endcase
        end
    endfunction

    wire [31:0] selected_read =
        rom_page ? rom_read(page_offset) :
        scs_page ? component_id_read(4'hE, 12'h000, page_offset) :
        dwt_page ? component_id_read(4'hE, 12'h002, page_offset) :
        fpb_page ? component_id_read(4'hE, 12'h003, page_offset) :
                   32'b0;

    wire decode_error =
        access &&
        (!(rom_entry_window ||
           rom_memtype_window ||
           (rom_page && id_window) ||
           (scs_page && id_window) ||
           (dwt_page && id_window) ||
           (fpb_page && id_window)));

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            pready  <= 1'b0;
            prdata  <= 32'b0;
            pslverr <= 1'b0;
        end else begin
            pready  <= 1'b0;
            pslverr <= 1'b0;
            if (access && !pready) begin
                prdata  <= selected_read;
                pslverr <= pwrite || decode_error;
                pready  <= 1'b1;
            end
        end
    end
endmodule
