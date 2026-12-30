#!/bin/bash
# usage: via job.sh; builds fixed main twice in scratch: with a probe, and with probe + guard.
O=$WT_ROOT/results/logs/diag_xor; mkdir -p $O
one () { D=/tmp/diag_$1; rm -rf $D; mkdir -p $D; git -C $WT_ROOT/.. archive 321ca0e | tar x -C $D; cp -r $WT_ROOT/wt_main_fix/window_poc/lb_* $D/window_poc/; cd $D
python3 - $1 <<'P'
import sys
p='src_Core/CPU/WindowBuffer.bsv'; s=open(p).read()
a='''	 if (n >= 4) begin
'''
assert s.count(a)==1
s=s.replace(a,'''	 if (rg_fetch_idx >= rg_count) $display ("%0d: OVERFETCH beat index %0d of %0d, held strips %0d", cur_cycle, rg_fetch_idx, rg_count, n);
'''+a)
if sys.argv[1]=='guard':
    b='   method Bool mem_req_valid = rg_dma_req;\n'; assert s.count(b)==1
    s=s.replace(b,'   method Bool mem_req_valid = rg_dma_req && (rg_fetch_idx < rg_count);\n')
open(p,'w').write(s)
P
  B=$D/builds/RV32ACIMU_Piccolo_verilator; export PICCOLO_BUILD=$B
  ( cd $B && make full_clean && make WINDOW_LB=lb_128x128_k3_p8 LPACE=0 WIN_DRAIN_MODE=scalar compile && rm -rf obj_dir exe_HW_sim && make WINDOW_LB=lb_128x128_k3_p8 LPACE=0 WIN_DRAIN_MODE=scalar simulator ) > $O/build_$1.log 2>&1 || { echo "$1 BUILD FAIL"; return; }
  ( cd sdk; ./piccolo-run $WT_ROOT/elf/g9.elf ) > $O/run_$1.log 2>&1
  echo "== fixed main + $1: rules never fire: $(grep -c 'can never fire' $O/build_$1.log)"; grep -E "OVERFETCH|XOR_FAIL|FEED|FRAME|GOLDEN" $O/run_$1.log; }
one probe & one guard & wait
