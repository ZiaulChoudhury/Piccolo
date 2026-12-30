# usage: vivado -mode batch -source wb_power/tcl/power_vectorless.tcl -tclargs <build dir>
set b [lindex $argv 0]
open_checkpoint $b/dcp/post_route.dcp
# Vivado defaults throughout. Do not call set_switching_activity.
if {[catch {report_power -hierarchical_depth 4 -file $b/reports/power_vectorless.rpt}]} {
  report_power -file $b/reports/power_vectorless.rpt
}
report_operating_conditions -file $b/reports/operating_conditions.txt
puts "POWER_DONE"
