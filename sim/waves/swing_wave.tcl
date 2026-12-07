# Report figure: swing detector replaying a recorded Nunchuk swing (swing_replay_tb).
open_wave_config C:/Users/aryan/ECE385Final/sim/waves/swing.wcfg
set c [add_condition -notrace {/swing_replay_tb/throw_pulse == 1} {stop}]
run all
remove_conditions $c
run 60 us
