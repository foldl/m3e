set_device -name GW2A-18C GW2A-LV18PG256C8/I7
add_file "impl/gwsynthesis/m3e.vg"
add_file "src/m3e.cst"
add_file "src/m3e.sdc"
set_option -top_module m3e_top
set_option -verilog_std v2001
set_option -global_freq 27
set_option -output_base_name m3e
set_option -use_sspi_as_gpio 1
run pnr
