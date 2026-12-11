# Portable isolated build. Never rewrites the user's .xpr/.bd/.bda or rev12 bitstream.
set root [file normalize [file dirname [info script]]]
cd $root
set out $root/build/rev14
file mkdir $out
create_project -force rev14 $out/project -part xc7s50csga324-1
set_property ip_repo_paths [list $root/ip_repo] [current_project]
update_ip_catalog
file mkdir $out/ip
foreach ip {clk_wiz_0 hdmi_tx_0} {
    import_ip -files $root/Strike-Urbana.srcs/sources_1/ip/$ip/$ip.xci
    set_property generate_synth_checkpoint false [get_files $ip.xci]
}
set_property CONFIG.PRIM_SOURCE No_buffer [get_ips clk_wiz_0]
file mkdir $out/bd/microblaze
import_files -norecurse $root/Strike-Urbana.srcs/sources_1/bd/microblaze/microblaze.bd
set_property synth_checkpoint_mode None [get_files microblaze.bd]
open_bd_design [get_files microblaze.bd]
set_property CONFIG.PRIM_SOURCE No_buffer [get_bd_cells clk_wiz_1]
validate_bd_design
save_bd_design
generate_target all [get_files microblaze.bd]
generate_target all [get_ips {clk_wiz_0 hdmi_tx_0}]
write_hw_platform -fixed -force -file $out/rev14.xsa
set srcs [list rtl/bowling_pkg.sv lab6_baseline/rtl/VGA_controller.sv lab5/hex_driver.sv]
foreach f [glob $root/rtl/*.sv] {
    set name [file tail $f]
    if {$name ni {bowling_pkg.sv bowling_motion.sv swing_telemetry.sv nunchuk_uart_logger.sv}} {lappend srcs $f}
}
read_verilog -sv $srcs
read_xdc $root/lab6_baseline/constraints/mb_usb_hdmi_top.xdc
read_xdc $root/constraints/nunchuk.xdc
read_xdc $root/constraints/bowling_audio.xdc
read_xdc $root/constraints/bowling_controls.xdc
read_xdc $root/constraints/mouse_cdc.xdc
set_property top bowling_top [get_filesets sources_1]
set_param general.maxThreads 4
synth_design -top bowling_top -part xc7s50csga324-1 -directive AreaOptimized_high -generic MUSIC_TRACK=1
report_utilization -hierarchical -file $out/synth_hier.rpt
write_checkpoint -force $out/synth.dcp
if {[info exists ::env(SYNTH_ONLY)]} {exit}
opt_design -directive ExploreArea
place_design
route_design
report_timing_summary -file $out/timing.rpt
report_utilization -file $out/utilization.rpt
report_utilization -hierarchical -hierarchical_depth 3 -file $out/hierarchy.rpt
report_cdc -file $out/cdc.rpt
write_checkpoint -force $out/routed.dcp
set setup_slack [get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]
set hold_slack [get_property SLACK [get_timing_paths -delay_type min -max_paths 1]]
if {$setup_slack < 0 || $hold_slack < 0} {error "Timing failed; inspect build/rev14/timing.rpt before using this build"}
source $root/sw/export_mouse_memory.tcl
rev13_write_memory_map $out/microblaze.mmi
write_bitstream -force $out/Strike-Urbana-rev14.bit
close_project
