set root [file normalize [file join [file dirname [info script]] ..]]
set top pin_unit
set prefix pin_dsp
if {[llength $argv] && [lindex $argv 0] eq "ell_unit"} {set top ell_unit;set prefix ell_dsp}
read_verilog -sv $root/rtl/render_units.sv
synth_design -top $top -part xc7s50csga324-1 -mode out_of_context
report_utilization -file $root/build/rev13/${prefix}_util.rpt
write_checkpoint -force $root/build/rev13/${prefix}.dcp
write_verilog -force -mode funcsim $root/build/rev13/${prefix}_netlist.v
