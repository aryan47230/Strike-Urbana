# Report figure: first throw of physics_xcheck_tb (bit-exact check against the Python model).
set tb /physics_xcheck_tb
add_wave_divider "Handshake with the testbench"
add_wave $tb/clk $tb/start $tb/step $tb/busy $tb/done
add_wave_divider "Throw inputs"
add_wave -radix dec $tb/x0 $tb/spin
add_wave -radix unsigned $tb/speed
add_wave_divider "Ball (1/65536 in units)"
add_wave -radix dec $tb/ball_x $tb/ball_y $tb/spin_q
add_wave $tb/ball_active
add_wave_divider "Events and pins"
add_wave $tb/ev_ball_hit $tb/ev_pin_fall
add_wave -radix bin $tb/standing_mask
add_wave_divider "Engine internals"
add_wave $tb/dut/st
add_wave -radix unsigned $tb/dut/steps $tb/dut/pi $tb/dut/pj
foreach s {ball_x ball_y} {
  catch {set_property DISPLAY_STYLE analog [get_waves $tb/$s]}
  catch {set_property ANALOG_HEIGHT 80 [get_waves $tb/$s]}
}
run 1010 us
