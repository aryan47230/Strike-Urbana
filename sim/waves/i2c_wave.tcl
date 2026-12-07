# Report figure: Nunchuk I2C reads (nunchuk_reader_tb, 2-wire open-drain bus with a model slave).
set tb /nunchuk_reader_tb
add_wave_divider "I2C bus"
add_wave $tb/scl $tb/sda $tb/slave_low
add_wave_divider "Reader state"
add_wave $tb/dut/state
add_wave -radix unsigned $tb/dut/transaction $tb/dut/byte_index $tb/dut/bit_index
add_wave $tb/dut/ack_phase
add_wave -radix hex $tb/dut/transmit
add_wave_divider "Decoded report"
add_wave $tb/valid $tb/sample_tick
add_wave -radix unsigned $tb/joy_x $tb/joy_y $tb/accel_x $tb/accel_y $tb/accel_z
add_wave $tb/c_down $tb/z_down
add_wave -radix unsigned $tb/packet_errors
run all
