# End-to-end C SDK Hello-world test with caches and SWD enabled.

set script_path [file normalize [info script]]
set project_dir [file dirname $script_path]
set repo_root   [file normalize [file join $project_dir ../..]]
set simulator_bin [file join $env(XILINX_VIVADO) bin]
set work_dir [file join $project_dir sim_work hello]

file delete -force $work_dir
file mkdir $work_dir
file mkdir [file join $work_dir impl]
file copy -force \
    [file join $project_dir impl firmware_bytes.hex] \
    [file join $work_dir impl firmware_bytes.hex]
cd $work_dir

set sources [list]
foreach rtl_file [lsort [glob -nocomplain \
        [file join $repo_root rtl *.v]]] {
    lappend sources $rtl_file
}
foreach source_dir [list core bus cache debug memory peripherals subsystem] {
    foreach rtl_file [lsort [glob -nocomplain \
            [file join $repo_root rtl $source_dir *.v]]] {
        lappend sources $rtl_file
    }
}
lappend sources \
    [file join $repo_root sim m3_axi_shared_memory_model.v] \
    [file join $repo_root sim m3_apb_test_reg.v] \
    [file join $repo_root sim tb_tang_m3_soc_thumb2_uart.v] \
    [file join $repo_root sim tb_z7020_hello.v]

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
    -i [file join $repo_root sim] \
    -i [file join $repo_root sim debug] {*}$sources]
run_tool [list [file join $simulator_bin xelab.bat] \
    tb_z7020_hello \
    -s tb_hello \
    -debug typical]
set result [run_tool [list [file join $simulator_bin xsim.bat] tb_hello \
    --runall]]

if {![string match "*PASS: cache-enabled SoC Thumb-2 UART Hello world*" \
        $result]} {
    error "Hello-world UART simulation did not report PASS"
}

puts "M3E_Z7020_HELLO_VERIFY_COMPLETE=1"

