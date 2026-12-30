# usage: vivado -mode batch -source wb_power/tcl/power_saif.tcl -tclargs <build dir>
set b [lindex $argv 0]
open_checkpoint $b/dcp/post_route.dcp
read_saif -strip_path main/top/soc_top/core $b/saif/sobel.saif
# The command needs a list of objects. Without activity it cannot fail the power estimate.
catch {report_switching_activity -average -file $b/reports/switching_activity.rpt [get_nets -hierarchical]}
if {[catch {report_power -hierarchical_depth 4 -file $b/reports/power_saif.rpt}]} {
  report_power -file $b/reports/power_saif.rpt
}
puts "SAIF_POWER_DONE"
