create_project -in_memory -part xc7z020clg484-2
link_design -part xc7z020clg484-2
set pin_names {
    M19
    H15 J15
    G21 J21 M21 H22 J22 K21
    M22 N22
    P21 R21 R20 G20 H20 J20 K19 N20
}
foreach pin_name $pin_names {
    set pin [get_package_pins $pin_name]
    puts [format "%s bank=%s func=%s clk=%s global=%s vref=%s" \
        $pin_name \
        [get_property BANK $pin] \
        [get_property PIN_FUNC $pin] \
        [get_property IS_CLK_CAPABLE $pin] \
        [get_property IS_GLOBAL_CLK $pin] \
        [get_property IS_VREF $pin]]
}
close_project
