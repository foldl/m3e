set_device -name GW2A-18C GW2A-LV18PG256C8/I7

add_file "../../rtl/cortex_m3_core.v"
add_file "../../rtl/cortex_m3_soc.v"
add_file "src/m3e_top.v"
add_file "src/m3e.cst"
add_file "src/m3e.sdc"

foreach source [glob -nocomplain "../../rtl/core/*.v"] {
    add_file $source
}
foreach source [glob -nocomplain "../../rtl/bus/*.v"] {
    add_file $source
}
foreach source [glob -nocomplain "../../rtl/cache/*.v"] {
    add_file $source
}
foreach source [glob -nocomplain "../../rtl/debug/*.v"] {
    add_file $source
}
foreach source [glob -nocomplain "../../rtl/memory/*.v"] {
    if {[file tail $source] eq "m3_axi_ram_storage_portable.v"} {
        continue
    }
    add_file $source
}
add_file "src/m3_axi_ram_storage_gowin.v"
foreach source [glob -nocomplain "../../rtl/peripherals/*.v"] {
    add_file $source
}
foreach source [glob -nocomplain "../../rtl/subsystem/*.v"] {
    add_file $source
}

set_option -top_module m3e_top
set_option -verilog_std v2001
set_option -global_freq 27
set_option -output_base_name m3e
set_option -rw_check_on_ram 1
set_option -use_sspi_as_gpio 1

run all
