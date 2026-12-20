set_device -name GW2A-18C GW2A-LV18PG256C8/I7

add_file "../../rtl/cortex_m3_core.v"
add_file "../../rtl/cortex_m3_soc.v"
add_file "../../rtl/cortex_m3_soc_ahb.v"
add_file "src/m3e_top.v"
add_file "src/m3e.cst"
add_file "src/m3e.sdc"

foreach source [glob -nocomplain "../../rtl/core/*.v"] {
    add_file $source
}
foreach source [glob -nocomplain "../../rtl/bus/*.v"] {
    if {[string match "m3_axi*" [file tail $source]]} {
        continue
    }
    add_file $source
}
foreach source [glob -nocomplain "../../rtl/cache/*.v"] {
    add_file $source
}
foreach source [glob -nocomplain "../../rtl/debug/*.v"] {
    add_file $source
}
foreach source [glob -nocomplain "../../rtl/memory/*.v"] {
    if {[string match "m3_axi*" [file tail $source]] ||
        [file tail $source] eq "m3_ahb_ram_storage_portable.v"} {
        continue
    }
    add_file $source
}
add_file "src/m3_ahb_ram_storage_gowin.v"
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
set_option -rw_check_on_ram 0
set_option -use_sspi_as_gpio 1

# GowinSynthesis infers read-before-write (WRITE_MODE0=2'b10) for this
# true-dual-port RAM even though the controller never reads and writes in the
# same cycle. GW2A placement rejects that mode. Rewrite the inferred primitive
# parameter to normal write mode (2'b00), then run place and route on the
# validated netlist.
set netlist_file "impl/gwsynthesis/m3e.vg"
run syn

set netlist_read [open $netlist_file r]
set netlist_text [read $netlist_read]
close $netlist_read

set read_before_write "WRITE_MODE0=2'b10;"
set normal_write "WRITE_MODE0=2'b00;"
set mode_count 0
set search_index 0
while {[set found_index [string first $read_before_write $netlist_text \
                                                 $search_index]] >= 0} {
    incr mode_count
    set search_index [expr {$found_index + [string length $read_before_write]}]
}
if {$mode_count != 16} {
    error "Expected 16 read-before-write DPB parameters, found $mode_count"
}
set netlist_text [string map [list $read_before_write $normal_write] \
                           $netlist_text]
set netlist_write [open $netlist_file w]
puts -nonewline $netlist_write $netlist_text
close $netlist_write
puts "Patched $mode_count AHB RAM DPB parameters to normal-write mode"

run pnr
