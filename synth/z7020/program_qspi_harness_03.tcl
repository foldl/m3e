set script_path [file normalize [info script]]
set project_dir [file dirname $script_path]
set bitstream [file join $project_dir qspi_harness_03_test.bit]

open_hw
connect_hw_server -url localhost:3121
set targets [get_hw_targets]
if {[llength $targets] == 0} {
    error "No JTAG hardware targets were found"
}
open_hw_target [lindex $targets 0]

set programmable_device ""
foreach device [get_hw_devices] {
    refresh_hw_device -update_hw_probes false $device
    set part [get_property PART $device]
    if {[string match "xc7z020*" $part]} {
        set programmable_device $device
        break
    }
}
if {$programmable_device eq ""} {
    error "No xc7z020 programmable-logic device was found"
}

set_property PROGRAM.FILE $bitstream $programmable_device
program_hw_devices $programmable_device
puts "M3E_QSPI_HARNESS_03_PROGRAM_COMPLETE=$bitstream"
