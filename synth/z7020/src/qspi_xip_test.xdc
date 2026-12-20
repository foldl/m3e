create_clock -name clk -period 25.000 -waveform {0.000 12.500} [get_ports clk]

set_property PULLUP true [get_ports reset_n]
set_property PULLUP true [get_ports {spi_sclk spi_cs_n}]
set_property PULLUP true \
    [get_ports {spi_io[0] spi_io[1] spi_io[2] spi_io[3]}]

set_property -dict {PACKAGE_PIN M19 IOSTANDARD LVCMOS33} [get_ports clk]
set_property -dict {PACKAGE_PIN G21 IOSTANDARD LVCMOS33} [get_ports reset_n]
set_property -dict {PACKAGE_PIN K19 IOSTANDARD LVCMOS33} [get_ports spi_sclk]
set_property -dict {PACKAGE_PIN R20 IOSTANDARD LVCMOS33} [get_ports spi_cs_n]
set_property -dict {PACKAGE_PIN N20 IOSTANDARD LVCMOS33} [get_ports {spi_io[0]}]
set_property -dict {PACKAGE_PIN G20 IOSTANDARD LVCMOS33} [get_ports {spi_io[1]}]
set_property -dict {PACKAGE_PIN H20 IOSTANDARD LVCMOS33} [get_ports {spi_io[2]}]
set_property -dict {PACKAGE_PIN J20 IOSTANDARD LVCMOS33} [get_ports {spi_io[3]}]
set_property -dict {PACKAGE_PIN H15 IOSTANDARD LVCMOS33} [get_ports uart_txd]
