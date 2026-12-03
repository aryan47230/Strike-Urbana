# Onboard controls from the Lab 6.1 Urbana XDC.
set_property -dict {PACKAGE_PIN J1 IOSTANDARD LVCMOS25} [get_ports {bowl_button[0]}]
set_property -dict {PACKAGE_PIN G2 IOSTANDARD LVCMOS25} [get_ports {bowl_button[1]}]
set_property -dict {PACKAGE_PIN H2 IOSTANDARD LVCMOS25} [get_ports {bowl_button[2]}]
set_property -dict {PACKAGE_PIN G1 IOSTANDARD LVCMOS25} [get_ports accel_debug]
