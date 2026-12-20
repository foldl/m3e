# Single-process Vivado synthesis, implementation, and bitstream flow.

set script_path [file normalize [info script]]
set project_dir [file dirname $script_path]
set repo_root   [file normalize [file join $project_dir ../..]]
set run_dir     [file join $project_dir direct_run impl]
set reports_dir [file join $project_dir reports]
set build_jobs 16
if {[info exists ::env(M3E_VIVADO_JOBS)]} {
    set build_jobs $::env(M3E_VIVADO_JOBS)
}
set_param general.maxThreads $build_jobs
puts "M3E_Z7020_VIVADO_JOBS=$build_jobs"

file mkdir $run_dir
file mkdir $reports_dir
cd $run_dir

set sources [list]
foreach source_file [lsort [glob -nocomplain \
        [file join $repo_root rtl *.v]]] {
    lappend sources $source_file
}
foreach source_dir [list core bus cache debug memory peripherals subsystem] {
    foreach source_file [lsort [glob -nocomplain \
            [file join $repo_root rtl $source_dir *.v]]] {
        if {[file tail $source_file] eq "m3_axi_ram_storage_portable.v" ||
            [file tail $source_file] eq "m3_ahb_ram_storage_portable.v"} {
            continue
        }
        lappend sources $source_file
    }
}
lappend sources [file join $project_dir src m3e_zynq_top.v]
lappend sources [file join $project_dir src m3e_zynq_boot_ram.v]
lappend sources [file join $project_dir src m3_axi_ram_storage_xpm.v]
lappend sources [file join $project_dir src m3_ahb_ram_storage_xpm.v]
lappend sources [file join $env(XILINX_VIVADO) \
    data ip xpm xpm_memory hdl xpm_memory.sv]

read_verilog -sv {*}$sources
read_xdc [file join $project_dir src m3e_zynq.xdc]
synth_design \
    -top m3e_zynq_top \
    -part xc7z020clg484-2 \
    -include_dirs [list [file join $repo_root rtl]] \
    -flatten_hierarchy rebuilt

report_utilization -hierarchical \
    -file [file join $reports_dir synthesis_utilization.rpt]
report_timing_summary -delay_type max -max_paths 20 -warn_on_violation \
    -file [file join $reports_dir synthesis_timing_summary.rpt]
write_checkpoint -force [file join $project_dir post_synth.dcp]

opt_design
place_design
route_design

set_property CFGBVS VCCO [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
write_bitstream -force -bin_file [file join $project_dir m3e_zynq_top.bit]

report_utilization -hierarchical \
    -file [file join $reports_dir implementation_utilization.rpt]
report_timing_summary -delay_type max -max_paths 20 -warn_on_violation \
    -file [file join $reports_dir implementation_timing_summary.rpt]
report_drc -file [file join $reports_dir implementation_drc.rpt]
write_checkpoint -force [file join $project_dir post_route.dcp]

set implementation_wns [get_property SLACK \
    [get_timing_paths -delay_type max -max_paths 1]]
puts "M3E_Z7020_IMPLEMENTATION_WNS_NS=$implementation_wns"
if {$implementation_wns < 0.0} {
    error "Zynq-7020 implementation timing is not met: WNS=$implementation_wns ns"
}

puts "M3E_Z7020_BITSTREAM=[file join $project_dir m3e_zynq_top.bit]"
puts "M3E_Z7020_BUILD_COMPLETE=1"

