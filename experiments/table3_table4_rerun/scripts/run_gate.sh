#!/bin/bash
# Section 5.2: reproduce the unfixed numbers. usage: run_gate.sh table3|table4
export HOME=/home/ziaulc USER=ziaulc LANG=en_US.UTF-8 PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin
source /wrk/xhdhdnobkup4/ziaulc/piccolo_tools/env_rerun.sh; source "$(dirname "$0")/env.sh"
set -euo pipefail
WT="$WT_ROOT/wt_$1"; BUILD="$WT/builds/RV32ACIMU_Piccolo_verilator"; LOGS="$WT_ROOT/results/logs/gate"; export PICCOLO_BUILD="$BUILD"
mkdir -p "$LOGS"
EXTRA=""; [ "$1" = table4 ] && EXTRA="WIN_DRAIN_MODE=scalar"
git -C "$WT" log --oneline -1; git -C "$WT" status --short | head
( cd "$BUILD" && make full_clean && make WINDOW_LB=lb_16x16_k3_p8 LPACE=0 $EXTRA compile && rm -rf obj_dir exe_HW_sim \
  && make WINDOW_LB=lb_16x16_k3_p8 LPACE=0 $EXTRA simulator ) > "$LOGS/build_$1.log" 2>&1 || { echo "BUILD FAIL"; exit 1; }
if [ "$1" = table3 ]; then
  for MODE in C_PREP C2_DSTART C_SW C4_PINGPONG C4_INSTR; do
    ( cd "$WT/sdk"; ./piccolo-clang -O2 examples/window_poc_roofline.c -DWIN_IMG=16 -DWIN_K=3 -DWIN_P=8 -DMODE_$MODE -o "$WT_ROOT/elf/gate_$MODE.elf"
      timeout 600 ./piccolo-run "$WT_ROOT/elf/gate_$MODE.elf" ) > "$LOGS/run_16p8_$MODE.log" 2>&1 || true
  done
else
  ( cd "$WT/sdk"; ./piccolo-clang -O3 -DWIN_IMG=16 -DWIN_K=3 -DWIN_P=8 examples/window_poc_vec_kernels.c -o "$WT_ROOT/elf/gate_veck.elf"
    timeout 600 ./piccolo-run "$WT_ROOT/elf/gate_veck.elf" ) > "$LOGS/veck_mem_16.log" 2>&1 || true
fi
echo "GATE_RUN_DONE $1 $(date +%T)"
