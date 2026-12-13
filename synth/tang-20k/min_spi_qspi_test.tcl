set_device -name GW2A-18C GW2A-LV18PG256C8/I7

add_file "src/min_spi_qspi_test.v"
add_file "src/min_spi_qspi_test.cst"

set_option -top_module min_spi_qspi_test
set_option -verilog_std v2001
set_option -global_freq 27
set_option -output_base_name min_spi_qspi_test
set_option -use_sspi_as_gpio 1

run syn
run pnr
