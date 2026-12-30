#!/bin/bash
# Control for Table 3: the same ELF files on the unfixed schedule. The tree is the Table 3
# commit (P=16 shift and test program included) with only the pw_active change undone.
O=$WT_ROOT/results/logs/control_unfixed; mkdir -p $O
one () { IMG=$1; P=$2; LB=lb_${IMG}x${IMG}_k3_p$P; D=$WT_ROOT/ctl_${IMG}p$P; rm -rf $D; mkdir -p $D; git -C $WT_ROOT/wt_table3 archive HEAD | tar x -C $D
  PYTHONDONTWRITEBYTECODE=1 python3 - $D/window_poc/$LB <<'Q' || return
import sys,os; sys.path.insert(0,os.environ["WT_ROOT"]+"/wt_main_fix/window_poc")
from gen_lb_snapshot import unfix_schedule
for f in ("linebuffer.bsv","merger.bsv"):
    p=sys.argv[1]+"/"+f; s=unfix_schedule(open(p).read()); assert "any_active" not in s and "pw_active.send;" in s; open(p,"w").write(s)
Q
  B=$D/builds/RV32ACIMU_Piccolo_verilator; export PICCOLO_BUILD=$B
  ( cd $B && make full_clean && make WINDOW_LB=$LB LPACE=0 compile && rm -rf obj_dir exe_HW_sim && make WINDOW_LB=$LB LPACE=0 simulator ) > $O/build_$LB.log 2>&1 || { echo "BUILD FAIL $LB"; return; }
  for M in C4_PINGPONG C4_INSTR C2_DSTART; do timeout 1800 $D/sdk/piccolo-run $WT_ROOT/elf/roof_${IMG}_p${P}_$M.elf > $O/run_${IMG}p${P}_$M.log 2>&1; grep -q "ROOF: .*golden=PASS" $O/run_${IMG}p${P}_$M.log || echo "RUN FAIL ${IMG}p$P $M"; done; echo "done $LB $(date +%T)"; }
for c in "16 4" "16 8" "16 16" "128 4" "128 8" "128 16"; do one $c & done; wait
