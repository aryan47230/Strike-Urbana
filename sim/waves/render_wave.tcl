# Report figure (renderer_frame_tb): add the waves first, then run one video frame.
set tb /renderer_frame_tb
add_wave_divider "Beam position"
add_wave $tb/clk
add_wave -radix unsigned $tb/dx $tb/dy
add_wave $tb/frame_ce
add_wave_divider "Renderer control"
add_wave $tb/dut/fst
add_wave $tb/dut/div_go $tb/dut/div_done $tb/dut/sq_go $tb/dut/sq_done
add_wave_divider "Pixel out (4-bit per channel)"
add_wave -radix unsigned $tb/red $tb/green $tb/blue $tb/hud_mode
add_wave -radix hex $tb/hud_rgb
add_wave_divider "Scene"
add_wave -radix unsigned $tb/stage
run 4300 us
