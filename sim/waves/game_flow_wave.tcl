# Report figure: bowling_game + bowling_physics with the button fallback (game_flow_tb).
set tb /game_flow_tb
add_wave_divider "Inputs and tick"
add_wave $tb/game_ce
add_wave -radix bin $tb/buttons
add_wave_divider "Game state (stage: 0 MENU 1 SETUP 2 ROLL 3 RESULT 6 SWEEP 7 OVER 8 THINK 9 LINTRO 10 LEND)"
add_wave -radix unsigned $tb/stage $tb/frame $tb/ball_no
add_wave $tb/player $tb/cpu_turn
add_wave -radix unsigned $tb/banner $tb/pins_this_ball
add_wave -radix bin $tb/rack
add_wave -radix unsigned {$tb/total[0]} {$tb/total[1]}
add_wave_divider "Physics handshake"
add_wave $tb/ph_start $tb/ph_step $tb/ph_busy $tb/ph_done $tb/ph_ball_active $tb/ev_ball_hit
add_wave -radix dec $tb/ph_ball_y
add_wave -radix bin $tb/ph_mask
run RUNTIME
