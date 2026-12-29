# Out-of-context synthesis of one generated folder.
#   vivado -mode batch -source run_synth.tcl -tclargs <generated dir> <part>
# Reports go to the current directory. Uses only the files listed in files.f.
set dir  [file normalize [lindex $argv 0]]
set part [lindex $argv 1]

set fp [open $dir/files.f r]
foreach f [split [string trim [read $fp]] "\n"] { read_verilog $dir/$f }
close $fp
read_xdc $dir/constraints.xdc

synth_design -top mkHardware -part $part -mode out_of_context
report_utilization -file utilization.rpt
# By default Vivado leaves out instances with fewer than 50 cells.
report_utilization -hierarchical -hierarchical_min_primitive_count 0 -file utilization_hier.rpt
report_timing_summary -no_detailed_paths -file timing_synth.rpt
puts "SYNTH_DONE"
