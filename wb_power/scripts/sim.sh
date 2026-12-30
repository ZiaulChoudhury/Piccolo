#!/usr/bin/env bash
# usage: sim.sh <run name> <rtl|net> <core rtl dir or netlist>
set -euo pipefail
name=$1; kind=$2; core=$3
d=wb_power/sim/run_${name}_${kind}
rm -rf "$d"; mkdir -p "$d"
(cd "$d" && python3 ../../scripts/elf_to_hex.py "../$name.elf" Mem.hex)
python3 wb_power/scripts/make_sim.py "$d" "$core"
cd "$d"
if [ "$kind" = rtl ]; then
  xvlog --relax src/*.v > xvlog.out
  xelab --relax --timescale 1ns/1ps --override_timeunit --override_timeprecision \
        main -s snap > xelab.out
  xsim snap -tclbatch ../run.tcl > sim.log 2>&1
else
  xvlog --relax src/*.v "$XILINX_VIVADO/data/verilog/src/glbl.v" > xvlog.out
  # No --override_timeunit here: glbl.v and the unisims are written in ps.
  xelab --relax --debug typical --timescale 1ns/1ps \
        -L unisims_ver -L secureip main glbl -s snap > xelab.out
  xsim snap -tclbatch ../saif.tcl > sim.log 2>&1
fi
grep -E 'MARKER|POWER|ERROR|TIMEOUT' sim.log || true
grep -q 'POWER PASS' sim.log && [ -f end.txt ]
