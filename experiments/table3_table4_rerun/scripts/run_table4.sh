#!/bin/bash
set -euo pipefail
WT="$WT_ROOT/wt_table4"
BUILD="$WT/builds/RV32ACIMU_Piccolo_verilator"
LOGS="$WT_ROOT/results/logs/table4"
mkdir -p "$LOGS" "$WT_ROOT/elf"
export PICCOLO_BUILD="$BUILD"
guard() { python3 -c 'import subprocess,sys; sys.exit(subprocess.run(sys.argv[2:],timeout=int(sys.argv[1])).returncode)' "$@"; }

for IMG in 16 128; do
  LB="lb_${IMG}x${IMG}_k3_p8"
  echo "=== Building $LB ==="
  ( cd "$BUILD" &&
    make full_clean &&
    make WINDOW_LB="$LB" LPACE=0 WIN_DRAIN_MODE=scalar compile &&
    rm -rf obj_dir exe_HW_sim &&
    make WINDOW_LB="$LB" LPACE=0 WIN_DRAIN_MODE=scalar simulator
  ) > "$LOGS/build_$LB.log" 2>&1 || { echo "BUILD FAIL $LB"; exit 1; }
  test -x "$BUILD/exe_HW_sim"

  for pair in vec:veck_mem gen:genk; do
    SRC="window_poc_${pair%%:*}_kernels"; TAG="${pair##*:}"
    ELF="$WT_ROOT/elf/${TAG}_$IMG.elf"; LOG="$LOGS/${TAG}_$IMG.log"
    ( cd "$WT/sdk"
      ./piccolo-clang -O3 -DWIN_IMG="$IMG" -DWIN_K=3 -DWIN_P=8 examples/$SRC.c -o "$ELF"
    ) > "$LOG" 2>&1 || { echo "COMPILE FAIL $LOG"; exit 1; }
    guard 3600 "$WT/sdk/piccolo-run" "$ELF" >> "$LOG" 2>&1 || true
    grep -q "$SRC: PASS img=$IMG" "$LOG" || { echo "RUN FAIL $LOG"; exit 1; }
  done
done
