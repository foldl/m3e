set script_path [file normalize [info script]]
set project_dir [file dirname $script_path]
set repo_root   [file normalize [file join $project_dir ../..]]
set run_dir     [file join $project_dir direct_test qspi_harness_03]
set bitstream   [file join $project_dir qspi_harness_03_test.bit]

file mkdir $run_dir
cd $run_dir

read_verilog -sv [list \
    [file join $repo_root rtl peripherals m3_w25q64_ahb.v] \
    [file join $project_dir src qspi_xip_test.v] \
    [file join $project_dir src qspi_harness_test.v]]
read_xdc [file join $project_dir src qspi_xip_test.xdc]

synth_design -top qspi_harness_test -part xc7z020clg484-2
set_property CFGBVS VCCO [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
opt_design
place_design
route_design
write_bitstream -force -bin_file $bitstream

puts "M3E_QSPI_HARNESS_03_BITSTREAM=$bitstream"
