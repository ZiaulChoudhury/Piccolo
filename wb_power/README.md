# Power estimates for the whole core

Vivado power estimates of Piccolo with and without the window buffer, on the VU9P at 100 MHz.
Results: [`REPORT.md`](REPORT.md) and [`results.csv`](results.csv).

Run from the repository root, with Vivado 2027.1 (`vivado`, `xvlog`, `xelab`, `xsim`), `clang` and
`ld.lld` with RISC-V support, and Python 3.8 or later in `PATH`. `XILINX_VIVADO` must be set.

```bash
# A: place and route. B: vectorless power.
for b in stock fixed reconf; do
  python3 wb_power/scripts/prepare.py wb_reconf/builds/$b wb_power/builds/$b/rtl_src
  vivado -mode batch -nojournal -nolog -source wb_power/tcl/impl.tcl \
    -tclargs wb_power/builds/$b/rtl_src wb_power/builds/$b xcvu9p-flga2104-2L-e > wb_power/builds/$b/impl.log 2>&1
  vivado -mode batch -nojournal -nolog -source wb_power/tcl/power_vectorless.tcl \
    -tclargs wb_power/builds/$b > wb_power/builds/$b/power_vectorless.log 2>&1
done

# C: Sobel on the routed netlists, then power from the recorded activity.
export PICCOLO_CLANG="$(command -v clang)"
F="-O3 -DW=64 -DH=32 -DEXPECT=$(python3 wb_power/scripts/checksum.py 64 32)u"
sdk/piccolo-clang $F -DSW wb_power/sim/power_sobel.c -o wb_power/sim/stock_sw.elf
sdk/piccolo-clang $F      wb_power/sim/power_sobel.c -o wb_power/sim/reconf_wb.elf
for r in "stock_sw stock" "reconf_wb reconf"; do set -- $r
  wb_power/scripts/sim.sh $1 rtl wb_reconf/builds/$2/rtl                             # check on the RTL
  wb_power/scripts/sim.sh $1 net wb_power/builds/$2/netlist/mkCore_funcsim.v         # records kernel.saif
  mkdir -p wb_power/builds/$2/saif
  cp wb_power/sim/run_$1_net/kernel.saif wb_power/builds/$2/saif/sobel.saif
  cp wb_power/sim/run_$1_net/{sim.log,start.txt,end.txt} wb_power/builds/$2/reports/
  vivado -mode batch -nojournal -nolog -source wb_power/tcl/power_saif.tcl \
    -tclargs wb_power/builds/$2 > wb_power/builds/$2/power_saif.log 2>&1
done

# D: other P. Needs bsc, verilator and make as well. Then prepare, impl and vectorless power as above,
# with wb_power/builds/reconf_p24 as the input of prepare.py.
wb_power/scripts/sweep.sh 24
wb_power/scripts/sweep.sh 32

python3 wb_power/scripts/collect_results.py      # results.csv and REPORT.md
```

`wb_power/builds/<build>/reports/` has all Vivado reports. Checkpoints, netlists and activity files
are not in git.
