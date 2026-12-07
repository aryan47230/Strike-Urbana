# Report figure: bowling_game + bowling_physics with the button fallback (chaos_flow_tb).
set tb /chaos_flow_tb
add_wave_divider "Inputs and tick"
add_wave $tb/game_ce
add_wave -radix bin $tb/buttons
add_wave_divider "Game state (stage: 0 MENU 1 SETUP 2 ROLL 3 RESULT 6 SWEEP 7 OVER 8 THINK 9 LINTRO 10 LEND)"
add_wave -radix unsigned $tb/stage $tb/frame $tb/ball_no
add_wave $tb/player $tb/cpu_turn
add_wave_divider "Chaos level state"
add_wave $tb/chaos
add_wave -radix unsigned $tb/clevel $tb/lives $tb/cshot $tb/shots $tb/cprog $tb/goal $tb/stars
add_wave $tb/lend_ok $tb/chaos_win
add_wave_divider "Level hazards and tools"
add_wave $tb/jump_en $tb/ph_jump $tb/ph_jumped $tb/ph_picked $tb/ph_blocked $tb/ev_wall
add_wave -radix unsigned $tb/ph_pk
add_wave -radix dec $tb/ph_ball_z
add_wave -radix bin $tb/ph_mask
run RUNTIME
