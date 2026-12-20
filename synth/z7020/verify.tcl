# Focused Vivado Simulator checks for the FPGA-facing RTL modifications.

set script_path [file normalize [info script]]
set project_dir [file dirname $script_path]
set repo_root   [file normalize [file join $project_dir ../..]]
set simulator_bin [file join $env(XILINX_VIVADO) bin]
set output_dir [file join $project_dir sim_work]
file mkdir $output_dir

proc run_tool {arguments} {
    if {[catch {exec {*}$arguments 2>@1} output]} {
        puts $output
        error "Command failed: [lindex $arguments 0]"
    }
    puts $output
}

proc run_cache_test {repo_root simulator_bin output_dir top rtl_file test_file} {
    file delete -force $output_dir
    file mkdir $output_dir
    cd $output_dir
    run_tool [list [file join $simulator_bin xvlog.bat] -sv \
        -i [file join $repo_root rtl] $rtl_file $test_file]
    run_tool [list [file join $simulator_bin xelab.bat] \
        $top -s $top -debug typical]
    run_tool [list [file join $simulator_bin xsim.bat] $top -runall]
}

proc run_root_test {repo_root simulator_bin output_dir top test_sources} {
    file delete -force $output_dir
    file mkdir $output_dir
    file mkdir [file join $output_dir tests]
    set bootloader_data \
        [file join $repo_root synth z7020 src bootloader.mem]
    if {[file exists $bootloader_data]} {
        file copy -force $bootloader_data \
            [file join $output_dir bootloader.mem]
        file mkdir [file join $output_dir synth z7020 src]
        file copy -force $bootloader_data \
            [file join $output_dir synth z7020 src bootloader.mem]
    }
    foreach hex_file [glob -nocomplain [file join $repo_root tests *.hex]] {
        file copy -force $hex_file [file join $output_dir tests]
    }
    cd $output_dir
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
    lappend sources {*}$test_sources
    run_tool [list [file join $simulator_bin xvlog.bat] -sv -relax \
        -i [file join $repo_root rtl] \
        -i [file join $repo_root sim] \
        -i [file join $repo_root sim debug] {*}$sources]
    run_tool [list [file join $simulator_bin xelab.bat] \
        $top -s $top -debug typical]
    run_tool [list [file join $simulator_bin xsim.bat] $top -runall]
}

run_cache_test $repo_root $simulator_bin \
    [file join $output_dir data_cache] \
    tb_m3_data_cache \
    [file join $repo_root rtl cache m3_data_cache.v] \
    [file join $repo_root sim cache tb_m3_data_cache.v]

run_cache_test $repo_root $simulator_bin \
    [file join $output_dir instruction_cache] \
    tb_m3_instruction_cache \
    [file join $repo_root rtl cache m3_instruction_cache.v] \
    [file join $repo_root sim cache tb_m3_instruction_cache.v]

run_cache_test $repo_root $simulator_bin \
    [file join $output_dir flash_cacheability] \
    tb_m3_flash_cacheability_gate \
    [file join $repo_root rtl cache m3_flash_cacheability_gate.v] \
    [file join $repo_root sim cache tb_m3_flash_cacheability_gate.v]

run_root_test $repo_root $simulator_bin \
    [file join $output_dir icache_flash] \
    tb_m3_icache_flash_window \
    [list [file join $repo_root sim cache tb_m3_icache_flash_window.v]]

run_root_test $repo_root $simulator_bin \
    [file join $output_dir boot_ram] \
    tb_m3_zynq_boot_ram \
    [list \
        [file join $repo_root synth z7020 src m3e_zynq_boot_ram.v] \
        [file join $repo_root sim tb_m3_zynq_boot_ram.v]]

run_root_test $repo_root $simulator_bin \
    [file join $output_dir boot_flash] \
    tb_m3_boot_flash \
    [list [file join $repo_root sim tb_m3_boot_flash.v]]

run_root_test $repo_root $simulator_bin \
    [file join $output_dir irq] \
    tb_m3_irq \
    [list \
        [file join $repo_root sim m3_memory_model.v] \
        [file join $repo_root sim tb_m3_irq.v]]

run_root_test $repo_root $simulator_bin \
    [file join $output_dir swd] \
    tb_m3_swj_dp \
    [list \
        [file join $repo_root sim debug m3_dap_apb_memory.v] \
        [file join $repo_root sim debug tb_m3_swj_dp.v]]

run_root_test $repo_root $simulator_bin \
    [file join $output_dir uart] \
    tb_m3_uart \
    [list [file join $repo_root sim peripherals tb_m3_uart.v]]

run_root_test $repo_root $simulator_bin \
    [file join $output_dir qspi] \
    tb_m3_qspi \
    [list [file join $repo_root sim peripherals tb_m3_qspi.v]]

run_root_test $repo_root $simulator_bin \
    [file join $output_dir w25q64] \
    tb_m3_w25q64_ahb \
    [list [file join $repo_root sim peripherals tb_m3_w25q64_ahb.v]]

run_root_test $repo_root $simulator_bin \
    [file join $output_dir gpio] \
    tb_m3_gpio \
    [list [file join $repo_root sim peripherals tb_m3_gpio.v]]

puts "M3E_ZYNQ_VERIFY_COMPLETE=1"

