# Report figure: bowling_game + bowling_physics with the button fallback (cpu_think_tb).
set tb /cpu_think_tb
add_wave_divider "Inputs and tick"
add_wave $tb/game_ce
add_wave -radix bin $tb/buttons
add_wave_divider "Game state (stage: 0 MENU 1 SETUP 2 ROLL 3 RESULT 6 SWEEP 7 OVER 8 THINK 9 LINTRO 10 LEND)"
add_wave -radix unsigned $tb/stage $tb/frame $tb/ball_no
add_wave $tb/player $tb/cpu_turn
add_wave -radix unsigned $tb/cpu_level
add_wave_divider "CPU dry runs"
add_wave $tb/display_hold
add_wave -radix unsigned $tb/game/cand $tb/game/best_cand $tb/game/best_pins
add_wave $tb/game/plan_done
add_wave_divider "Physics handshake"
add_wave $tb/ph_start $tb/ph_step $tb/ph_busy $tb/ph_done
add_wave -radix dec $tb/ph_x0 $tb/ph_spin
add_wave -radix unsigned $tb/ph_speed
add_wave -radix bin $tb/ph_mask
run RUNTIME
