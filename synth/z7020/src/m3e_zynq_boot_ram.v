`timescale 1ns/1ps

// Volatile boot RAM mapped at 0x0000_0000-0x0000_0FFF.
//
// The FPGA configuration initializes this 4 KiB RAM from BOOT_INIT_FILE, so
// the normal power-on/reset path executes the checked-in Flash bootloader.
// Unlike the former read-only ROM, the data AHB port accepts writes. A CMSIS-
// DAP probe can therefore replace the bootloader while debugging; the update
// survives core resets and is lost only when the FPGA is reconfigured.
module m3e_zynq_boot_ram #(
    parameter BOOT_INIT_FILE = "bootloader.mem"
) (
    input  wire        clk,
    input  wire        reset_n,

    input  wire [31:0] i_s_ahb_haddr,
    input  wire [2:0]  i_s_ahb_hsize,
    input  wire [1:0]  i_s_ahb_htrans,
    input  wire        i_s_ahb_hwrite,
    input  wire [3:0]  i_s_ahb_hprot,
    input  wire [31:0] i_s_ahb_hwdata,
    input  wire [3:0]  i_s_ahb_hstrb,
    input  wire        i_s_ahb_hready,
    output wire        i_s_ahb_hreadyout,
    output wire        i_s_ahb_hresp,
    output wire [31:0] i_s_ahb_hrdata,

    input  wire [31:0] d_s_ahb_haddr,
    input  wire [2:0]  d_s_ahb_hsize,
    input  wire [1:0]  d_s_ahb_htrans,
    input  wire        d_s_ahb_hwrite,
    input  wire [3:0]  d_s_ahb_hprot,
    input  wire [31:0] d_s_ahb_hwdata,
    input  wire [3:0]  d_s_ahb_hstrb,
    input  wire        d_s_ahb_hready,
    output wire        d_s_ahb_hreadyout,
    output wire        d_s_ahb_hresp,
    output wire [31:0] d_s_ahb_hrdata
);
    m3_ahb_lite_dual_port_ram #(
        .FIRMWARE_HEX(BOOT_INIT_FILE),
        .RAM_BYTES(4096),
        .LOAD_FIRMWARE(1),
        .ENABLE_LOW_ALIAS(1),
        .ENABLE_HIGH_ALIAS(0)
    ) storage (
        .clk(clk),
        .reset_n(reset_n),

        .i_s_ahb_haddr(i_s_ahb_haddr),
        .i_s_ahb_hsize(i_s_ahb_hsize),
        .i_s_ahb_htrans(i_s_ahb_htrans),
        .i_s_ahb_hwrite(i_s_ahb_hwrite),
        .i_s_ahb_hprot(i_s_ahb_hprot),
        .i_s_ahb_hwdata(i_s_ahb_hwdata),
        .i_s_ahb_hstrb(i_s_ahb_hstrb),
        .i_s_ahb_hready(i_s_ahb_hready),
        .i_s_ahb_hreadyout(i_s_ahb_hreadyout),
        .i_s_ahb_hresp(i_s_ahb_hresp),
        .i_s_ahb_hrdata(i_s_ahb_hrdata),

        .d_s_ahb_haddr(d_s_ahb_haddr),
        .d_s_ahb_hsize(d_s_ahb_hsize),
        .d_s_ahb_htrans(d_s_ahb_htrans),
        .d_s_ahb_hwrite(d_s_ahb_hwrite),
        .d_s_ahb_hprot(d_s_ahb_hprot),
        .d_s_ahb_hwdata(d_s_ahb_hwdata),
        .d_s_ahb_hstrb(d_s_ahb_hstrb),
        .d_s_ahb_hready(d_s_ahb_hready),
        .d_s_ahb_hreadyout(d_s_ahb_hreadyout),
        .d_s_ahb_hresp(d_s_ahb_hresp),
        .d_s_ahb_hrdata(d_s_ahb_hrdata)
    );
endmodule
