#!/bin/bash
# Diagnosis of XOR_FAIL: main without the fix, same program, 128x128 P=8 scalar. Scratch copy.
D=/tmp/diag_main; rm -rf $D; mkdir -p $D; git -C $WT_ROOT/.. archive 321ca0e | tar x -C $D; cd $D; O=$WT_ROOT/results/logs/diag_xor; mkdir -p $O
B=$D/builds/RV32ACIMU_Piccolo_verilator; export PICCOLO_BUILD=$B
( cd $B && make full_clean && make WINDOW_LB=lb_128x128_k3_p8 LPACE=0 WIN_DRAIN_MODE=scalar compile && rm -rf obj_dir exe_HW_sim && make WINDOW_LB=lb_128x128_k3_p8 LPACE=0 WIN_DRAIN_MODE=scalar simulator ) > $O/build_unfixed_main.log 2>&1 || { echo BUILD FAIL; exit 1; }
( cd sdk; ./piccolo-clang -O2 examples/window_poc_drain.c -DWIN_IMG=128 -DWIN_K=3 -DWIN_P=8 -o $D/d.elf && ./piccolo-run $D/d.elf ) > $O/run_unfixed_main.log 2>&1
grep -E "XOR_FAIL|FEED|FRAME|GOLDEN|freeze" $O/run_unfixed_main.log; cmp $D/d.elf $WT_ROOT/elf/g9.elf && echo "same program binary as the failing run"
