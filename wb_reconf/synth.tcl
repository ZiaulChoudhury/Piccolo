# Out-of-context synthesis of mkCore. No place-and-route.
#   vivado -mode batch -source wb_reconf/synth.tcl -tclargs <rtl folder> <report folder> <part>
# Reads every .v file of the folder. All ports of mkCore stay open.
set rtl  [file normalize [lindex $argv 0]]
set out  [file normalize [lindex $argv 1]]
set part [lindex $argv 2]

foreach f [lsort [glob $rtl/*.v]] { read_verilog $f }
read_xdc $rtl/constraints.xdc
# -max_uram 0: as in wb_area/synth.tcl, the overlap memory must stay in block RAM.
synth_design -top mkCore -part $part -mode out_of_context -max_uram 0

file mkdir $out
report_utilization -hierarchical -hierarchical_min_primitive_count 0 -file $out/utilization_hier.rpt
report_utilization -file $out/utilization.rpt
report_timing_summary -file $out/timing_summary.rpt

# Flip-flops by register name, to show what the storage in each module is.
array set n {}
foreach c [get_cells -hier -filter {IS_PRIMITIVE && PRIMITIVE_GROUP == REGISTER}] {
  regsub -all {\[\d+\]} $c {} name
  regsub {_reg(_rep.*|_inv.*)?$} $name {} name
  regsub {_\d+$} $name {_*} name
  incr n($name)
}
set f [open $out/registers.txt w]
puts $f "Flip-flops after synthesis by register, 32 or more"
foreach name [lsort [array names n]] { if {$n($name) >= 32} { puts $f [format "%6d  %s" $n($name) $name] } }
close $f

# The runtime registers and what depends on them.
set f [open $out/runtime_registers.txt w]
foreach r {rg_k rg_w} {
  set cells [get_cells -quiet -hier -filter "IS_PRIMITIVE && PRIMITIVE_GROUP == REGISTER && NAME =~ */${r}_reg*"]
  puts $f "$r: [llength $cells] flip-flops after synthesis"
  foreach c [lsort -dictionary $cells] {
    set d [get_nets -quiet -of [get_pins $c/D]]
    puts $f [format "  %-50s %-5s D driven by a constant: %-3s loads: %d" $c [get_property REF_NAME $c] \
      [expr {[regexp {const} $d] ? "yes" : "no"}] \
      [expr {[llength [get_pins -quiet -leaf -of [get_nets -of [get_pins $c/Q]]]] - 1}]]
  }
  if {[llength $cells]} {
    array unset e
    foreach p [all_fanout -flat -endpoints_only [get_pins -of $cells -filter {REF_PIN_NAME == Q}]] {
      set c [get_cells -quiet -of [get_pins -quiet $p]]
      if {$c eq ""} continue
      regsub -all {\[\d+\]} $c {} name
      regsub {_reg.*$} $name {} name
      regsub {_\d+$} $name {_*} name
      incr e($name)
    }
    puts $f "  registers and memories that depend on it (input pins):"
    foreach name [lsort [array names e]] { puts $f [format "  %6d  %s" $e($name) $name] }
  }
}
close $f
puts "SYNTH_DONE"
