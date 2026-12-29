# Vivado synthesis script for window-buffer configurations.
# Usage: vivado -mode batch -source run_synth.tcl -tclargs <generated_dir> <bsv_rtl_dir>
#
# Synthesizes mkHardware as the top module targeting xcvu9p-flga2104-2L-e (UltraScale+).
# Produces a utilization report in the generated directory.

set gen_dir [lindex $argv 0]
set bsv_rtl [lindex $argv 1]

# Read manifest for config info
set fp [open "${gen_dir}/manifest.txt" r]
set manifest [read $fp]
close $fp
puts "Synthesizing: $manifest"
puts "Source dir: $gen_dir"

# Create in-memory project
set part xcvu9p-flga2104-2L-e
create_project -in_memory -part $part synth_proj

# Read Verilog sources
read_verilog [glob ${gen_dir}/*.v]

# Read BSV library modules needed
read_verilog ${bsv_rtl}/BRAM2.v
read_verilog ${bsv_rtl}/FIFO2.v

# Read constraints
read_xdc ${gen_dir}/constraints.xdc

# Set top module
set_property top mkHardware [current_fileset]

# Run synthesis
synth_design -top mkHardware -part $part -mode out_of_context

# Generate utilization report
report_utilization -file ${gen_dir}/utilization.rpt
report_utilization -hierarchical -file ${gen_dir}/utilization_hier.rpt

# Print summary to stdout
puts "=== UTILIZATION SUMMARY ==="
report_utilization -return_string

puts "Synthesis complete. Reports written to ${gen_dir}/"
close_project
