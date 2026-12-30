# usage: vivado -mode batch -nojournal -nolog -source wb_power/tcl/impl.tcl -tclargs <rtl dir> <out dir> <part>
# Out-of-context synthesis as wb_reconf/synth.tcl, then opt, place, phys_opt, route, at 10.000 ns.
set rtl  [file normalize [lindex $argv 0]]
set out  [file normalize [lindex $argv 1]]
set part [lindex $argv 2]
file mkdir $out/reports $out/dcp $out/netlist
set_param general.maxThreads 8

foreach f [lsort [glob $rtl/*.v]] { read_verilog $f }
read_xdc $rtl/constraints.xdc
synth_design -top mkCore -part $part -mode out_of_context -max_uram 0
write_checkpoint -force $out/dcp/post_synth.dcp
report_utilization -hierarchical -hierarchical_min_primitive_count 0 -file $out/reports/synth_utilization_hier.rpt
report_utilization -file $out/reports/synth_utilization.rpt
report_timing_summary -file $out/reports/synth_timing_summary.rpt

# Out-of-context clock source, so that clock routing is modelled.
set_property HD.CLK_SRC BUFGCTRL_X0Y0 [get_ports CLK]

opt_design
place_design
phys_opt_design
route_design
write_checkpoint -force $out/dcp/post_route.dcp

report_utilization -file $out/reports/post_route_utilization.rpt
report_utilization -hierarchical -hierarchical_min_primitive_count 0 -file $out/reports/utilization_hier.rpt
report_timing_summary -delay_type min_max -max_paths 10 -file $out/reports/timing_summary.rpt
report_route_status -file $out/reports/route_status.rpt

write_verilog -force -mode funcsim $out/netlist/mkCore_funcsim.v

set wns [get_property SLACK [get_timing_paths -delay_type max]]
set whs [get_property SLACK [get_timing_paths -delay_type min]]
puts "ROUTE_DONE WNS=$wns WHS=$whs"
