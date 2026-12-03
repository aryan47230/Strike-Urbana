# Urbana V2I1 Pmod A S3 (JA2_N) and S2 (JA2_P). Adapter pull-ups go to 3.3 V.
set_property -dict {PACKAGE_PIN H14 IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 4} [get_ports nunchuk_sda]
set_property -dict {PACKAGE_PIN H13 IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 4} [get_ports nunchuk_scl]
