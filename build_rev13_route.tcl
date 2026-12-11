# Resume implementation from the latest synthesized revision 13 checkpoint.
set root [file normalize [file dirname [info script]]]
set out $root/build/rev13
cd $root
open_checkpoint $out/synth.dcp
set_param general.maxThreads 4
read_xdc $root/constraints/bowling_controls.xdc
opt_design -directive ExploreArea
report_utilization -file $out/after_opt.rpt
write_checkpoint -force $out/optimized.dcp
place_design
report_utilization -file $out/placed_utilization.rpt
route_design
report_timing_summary -file $out/timing.rpt
report_utilization -file $out/utilization.rpt
report_utilization -hierarchical -hierarchical_depth 3 -file $out/hierarchy.rpt
report_cdc -file $out/cdc.rpt
write_checkpoint -force $out/routed.dcp
set setup_slack [get_property SLACK [get_timing_paths -delay_type max -max_paths 1]]
set hold_slack [get_property SLACK [get_timing_paths -delay_type min -max_paths 1]]
if {$setup_slack < 0 || $hold_slack < 0} {error "Timing failed; inspect build/rev13/timing.rpt"}
source $root/sw/export_mouse_memory.tcl
rev13_write_memory_map $out/microblaze.mmi
write_bitstream -force $out/Strike-Urbana-rev13.bit
