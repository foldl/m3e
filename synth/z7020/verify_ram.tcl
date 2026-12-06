# Focused AXI RAM regression, runnable with a native Vivado installation.

set script_path [file normalize [info script]]
set project_dir [file dirname $script_path]
set repo_root   [file normalize [file join $project_dir ../..]]
set simulator_bin [file join $env(XILINX_VIVADO) bin]
set work_dir [file join $project_dir sim_work ram_fix]

file delete -force $work_dir
file mkdir $work_dir
cd $work_dir

proc run_tool {arguments} {
    if {[catch {exec {*}$arguments 2>@1} output]} {
        puts $output
        error "Command failed: [lindex $arguments 0]"
    }
    puts $output
    return $output
}

run_tool [list [file join $simulator_bin xvlog.bat] -sv -relax \
    -i [file join $repo_root rtl] \
    [file join $repo_root rtl memory m3_axi_dual_port_ram.v] \
    [file join $repo_root rtl memory m3_axi_ram_storage_portable.v] \
    [file join $repo_root sim tb_m3_axi_dual_port_ram.v]]
run_tool [list [file join $simulator_bin xelab.bat] \
    tb_m3_axi_dual_port_ram \
    -s tb_ram \
    -debug typical]
set result [run_tool [list [file join $simulator_bin xsim.bat] tb_ram \
    --runall]]

if {![string match "*PASS: parameterized RAM geometries and aliases*" \
        $result]} {
    error "RAM regression did not report PASS"
}

puts "M3E_Z7020_RAM_VERIFY_COMPLETE=1"
