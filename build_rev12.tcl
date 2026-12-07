set root {C:/Users/aryan/ECE385Final}
cd $root
rename source checkpoint_native_source
proc source {args} {
    set filename [lindex $args end]
    if {[file pathtype $filename] eq "relative" && ![file exists $filename]} {
        set sibling [file join [file dirname [info script]] $filename]
        if {[file exists $sibling]} { lset args end $sibling }
    }
    uplevel 1 [list checkpoint_native_source {*}$args]
}
open_project $root/Strike-Urbana.xpr
# drop any snapshot sources a baseline build registered in the project
set stale_snap [concat [get_files -quiet *rev9src*] [get_files -quiet *bowling_audio_packed.mem]]
if {[llength $stale_snap]} { remove_files $stale_snap }
set old_hex [get_files -quiet $root/lab6_baseline/rtl/hex_driver.sv]
if {[llength $old_hex]} { remove_files $old_hex }
foreach source_file {lab5/hex_driver.sv rtl/nunchuk_reader.sv rtl/accel_display.sv rtl/bowling_audio.sv rtl/nunchuk_swing.sv rtl/nunchuk_uart_logger.sv rtl/bowling_pkg.sv rtl/bowling_physics.sv rtl/bowling_game.sv rtl/render_units.sv rtl/bowling_hud.sv} {
    if {![llength [get_files -quiet $root/$source_file]]} { add_files -norecurse $root/$source_file }
}
if {![llength [get_files -quiet $root/constraints/nunchuk.xdc]]} {
    add_files -fileset constrs_1 -norecurse $root/constraints/nunchuk.xdc
}
if {![llength [get_files -quiet $root/constraints/bowling_audio.xdc]]} {
    add_files -fileset constrs_1 -norecurse $root/constraints/bowling_audio.xdc
}
if {![llength [get_files -quiet $root/assets/bowling_music.mem]]} {
    add_files -fileset sources_1 -norecurse $root/assets/bowling_music.mem
}
foreach m {assets/bowler_sprite.mem assets/wood_texture.mem assets/bowling_audio_lo.mem assets/bowling_audio_hi.mem assets/glyph.mem assets/hud_text.mem assets/hud_icons.mem assets/hud_thumb.mem assets/hud_thumb_pal.mem} {
    if {![llength [get_files -quiet $root/$m]]} { add_files -fileset sources_1 -norecurse $root/$m }
}
foreach stale {rtl/bowling_motion.sv rtl/swing_telemetry.sv} {
    set f [get_files -quiet $root/$stale]
    if {[llength $f]} { remove_files $f }
}
set_property source_mgmt_mode None [current_project]
set_property file_type SystemVerilog [get_files -filter {NAME =~ *.sv}]
reorder_files -fileset sources_1 -front [get_files $root/rtl/bowling_pkg.sv]
set_property top bowling_top [get_filesets sources_1]
set_property synth_checkpoint_mode None [get_files microblaze.bd]
open_bd_design [get_files microblaze.bd]
set_property CONFIG.PRIM_SOURCE No_buffer [get_bd_cells clk_wiz_1]
validate_bd_design
save_bd_design
set_property CONFIG.PRIM_SOURCE No_buffer [get_ips clk_wiz_0]
foreach ip {clk_wiz_0 hdmi_tx_0} {
    set_property generate_synth_checkpoint false [get_files $ip.xci]
}
generate_target all [get_files microblaze.bd]
generate_target all [get_ips {clk_wiz_0 hdmi_tx_0}]
set_param general.maxThreads 1
set_param synth.maxThreads 1
read_verilog -sv [list $root/rtl/bowling_pkg.sv $root/lab6_baseline/rtl/VGA_controller.sv     $root/lab5/hex_driver.sv $root/rtl/accel_display.sv $root/rtl/bowling_audio.sv $root/rtl/nunchuk_reader.sv     $root/rtl/nunchuk_swing.sv $root/rtl/nunchuk_uart_logger.sv $root/rtl/bowling_physics.sv $root/rtl/bowling_game.sv     $root/rtl/render_units.sv $root/rtl/bowling_hud.sv $root/rtl/bowling_renderer.sv $root/rtl/bowling_top.sv]
synth_design -top bowling_top -part xc7s50csga324-1 -directive AreaOptimized_high
opt_design -directive ExploreArea
place_design
route_design
report_timing_summary -file $root/rev12_timing.rpt
report_utilization -file $root/rev12_utilization.rpt
report_utilization -hierarchical -hierarchical_depth 3 -file $root/rev12_hier.rpt
write_bitstream -force $root/Strike-Urbana-rev12.bit
close_project
