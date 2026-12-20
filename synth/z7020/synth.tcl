# Reproducible Vivado 2018.3 synthesis flow for the M3E Zynq-7020 project.

set script_path [file normalize [info script]]
set project_dir [file dirname $script_path]
set repo_root   [file normalize [file join $project_dir ../..]]
set project_file [file join $project_dir z7020.xpr]

if {[llength [get_projects -quiet]] == 0} {
    open_project $project_file
} else {
    set opened_project [current_project]
    set opened_dir [file normalize [get_property DIRECTORY $opened_project]]
    if {$opened_dir ne [file normalize $project_dir]} {
        close_project
        open_project $project_file
    }
}

set project [current_project]
set sources [get_filesets sources_1]
set constraints [get_filesets constrs_1]

proc ensure_source {fileset path} {
    set normalized [file normalize $path]
    if {[llength [get_files -quiet $normalized]] == 0} {
        add_files -quiet -fileset $fileset $normalized
    }
}

set source_dirs [list \
    [file join $repo_root rtl/core] \
    [file join $repo_root rtl/bus] \
    [file join $repo_root rtl/cache] \
    [file join $repo_root rtl/debug] \
    [file join $repo_root rtl/memory] \
    [file join $repo_root rtl/peripherals] \
    [file join $repo_root rtl/subsystem] \
]

ensure_source sources_1 [file join $repo_root rtl cortex_m3_core.v]
ensure_source sources_1 [file join $repo_root rtl cortex_m3_soc.v]
ensure_source sources_1 [file join $repo_root rtl cortex_m3_soc_ahb.v]
foreach source_dir $source_dirs {
    foreach source_file [lsort [glob -nocomplain [file join $source_dir *.v]]] {
        if {[file tail $source_file] eq "m3_axi_ram_storage_portable.v" ||
            [file tail $source_file] eq "m3_ahb_ram_storage_portable.v"} {
            continue
        }
        ensure_source sources_1 $source_file
    }
}
ensure_source sources_1 [file join $project_dir src m3e_zynq_top.v]
ensure_source sources_1 [file join $project_dir src m3e_zynq_boot_ram.v]
ensure_source sources_1 \
    [file join $project_dir src m3_axi_ram_storage_xpm.v]
ensure_source sources_1 \
    [file join $project_dir src m3_ahb_ram_storage_xpm.v]
ensure_source sources_1 [file join $env(XILINX_VIVADO) \
    data ip xpm xpm_memory hdl xpm_memory.sv]

foreach stale_file [get_files -quiet *m3_fpga_ram_64k.v] {
    remove_files -quiet -fileset sources_1 $stale_file
}
foreach stale_file \
        [get_files -quiet *m3e_zynq_boot_rom.v] {
    remove_files -quiet -fileset sources_1 $stale_file
}
foreach stale_file \
        [get_files -quiet *m3_axi_ram_storage_portable.v] {
    remove_files -quiet -fileset sources_1 $stale_file
}
foreach stale_file \
        [get_files -quiet *m3_ahb_ram_storage_portable.v] {
    remove_files -quiet -fileset sources_1 $stale_file
}

set_property include_dirs [list [file join $repo_root rtl]] $sources
set_property top m3e_zynq_top $sources

set xdc_file [file join $project_dir src m3e_zynq.xdc]
if {[llength [get_files -quiet $xdc_file]] == 0} {
    add_files -quiet -fileset constrs_1 $xdc_file
}

update_compile_order -fileset sources_1
reset_run synth_1
launch_runs synth_1 -jobs 4
wait_on_run synth_1

set synthesis_run [get_runs synth_1]
set synthesis_progress [get_property PROGRESS $synthesis_run]
set synthesis_status [get_property STATUS $synthesis_run]
puts "M3E_ZYNQ_SYNTH_PROGRESS=$synthesis_progress"
puts "M3E_ZYNQ_SYNTH_STATUS=$synthesis_status"
if {$synthesis_progress ne "100%"} {
    error "Zynq-7020 synthesis did not complete: $synthesis_status"
}

open_run synth_1 -name synth_1

set reports_dir [file join $project_dir reports]
file mkdir $reports_dir

report_utilization -hierarchical \
    -file [file join $reports_dir synthesis_utilization.rpt]
report_timing_summary -delay_type max -max_paths 20 -warn_on_violation \
    -file [file join $reports_dir synthesis_timing_summary.rpt]
report_drc -file [file join $reports_dir synthesis_drc.rpt]
report_clock_utilization -file [file join $reports_dir synthesis_clock_utilization.rpt]

set worst_slack [get_property SLACK \
    [get_timing_paths -delay_type max -max_paths 1]]
puts "M3E_ZYNQ_POST_SYNTH_WNS_NS=$worst_slack"
if {$worst_slack < 0.0} {
    error "Zynq-7020 synthesis timing is not met: WNS=$worst_slack ns"
}

write_checkpoint -force [file join $project_dir post_synth.dcp]

set implementation_run [get_runs impl_1]
set_property STEPS.WRITE_BITSTREAM.ARGS.BIN_FILE true \
    $implementation_run
reset_run impl_1
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1

set implementation_progress [get_property PROGRESS $implementation_run]
set implementation_status [get_property STATUS $implementation_run]
puts "M3E_ZYNQ_IMPL_PROGRESS=$implementation_progress"
puts "M3E_ZYNQ_IMPL_STATUS=$implementation_status"
if {$implementation_progress ne "100%"} {
    error "Zynq-7020 implementation did not complete: $implementation_status"
}

open_run impl_1 -name impl_1
report_utilization -hierarchical \
    -file [file join $reports_dir implementation_utilization.rpt]
report_timing_summary -delay_type max -max_paths 20 -warn_on_violation \
    -file [file join $reports_dir implementation_timing_summary.rpt]
report_drc -file [file join $reports_dir implementation_drc.rpt]

set implementation_wns [get_property SLACK \
    [get_timing_paths -delay_type max -max_paths 1]]
puts "M3E_ZYNQ_IMPLEMENTATION_WNS_NS=$implementation_wns"
if {$implementation_wns < 0.0} {
    error "Zynq-7020 implementation timing is not met: WNS=$implementation_wns ns"
}

puts "M3E_ZYNQ_BITSTREAM=[file join $project_dir z7020.runs impl_1 m3e_zynq_top.bit]"
puts "M3E_ZYNQ_SYNTH_COMPLETE=1"

