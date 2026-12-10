create_clock -name clk_27m -period 37.037 -waveform {0 18.5185} [get_ports {clk}]
create_generated_clock -name clk_sys -source [get_ports {clk}] -master_clock clk_27m -divide_by 2 -add [get_nets {clk_sys}]
