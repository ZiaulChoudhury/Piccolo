# Out-of-context synthesis of one entry. No place-and-route.
#   vivado -mode batch -source wb_area/synth.tcl -tclargs wb_area/entries/3_4 xcvu9p-flga2104-2L-e
# Reads only the files named in files.f. Reports go to <entry>/reports.
set dir  [file normalize [lindex $argv 0]]
set part [lindex $argv 1]

set fp [open $dir/files.f r]
foreach f [split [string trim [read $fp]] "\n"] { read_verilog $dir/$f }
close $fp
read_xdc $dir/constraints.xdc

synth_design -top wb_synth_top -part $part -mode out_of_context
file mkdir $dir/reports
# By default Vivado leaves out instances with fewer than 50 cells.
report_utilization -hierarchical -hierarchical_min_primitive_count 0 -file $dir/reports/utilization_hier.rpt
report_utilization -file $dir/reports/utilization.rpt
report_timing_summary -file $dir/reports/timing_summary.rpt
puts "SYNTH_DONE"
