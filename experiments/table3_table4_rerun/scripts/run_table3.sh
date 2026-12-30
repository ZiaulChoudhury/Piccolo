#!/bin/bash
set -euo pipefail
WT="$WT_ROOT/wt_table3"
BUILD="$WT/builds/RV32ACIMU_Piccolo_verilator"
LOGS="$WT_ROOT/results/logs/table3"
mkdir -p "$LOGS" "$WT_ROOT/elf"
export PICCOLO_BUILD="$BUILD"

# Portable wall-clock guard.
guard() { python3 -c 'import subprocess,sys; sys.exit(subprocess.run(sys.argv[2:],timeout=int(sys.argv[1])).returncode)' "$@"; }

for cfg in "16 4" "16 8" "16 16" "128 4" "128 8" "128 16"; do
  set -- $cfg
  IMG=$1; P=$2
  LB="lb_${IMG}x${IMG}_k3_p$P"
  echo "=== Building $LB ==="
  ( cd "$BUILD" &&
    make full_clean &&
    make WINDOW_LB="$LB" LPACE=0 compile &&
    rm -rf obj_dir exe_HW_sim &&
    make WINDOW_LB="$LB" LPACE=0 simulator
  ) > "$LOGS/build_$LB.log" 2>&1 || { echo "BUILD FAIL $LB"; exit 1; }
  test -x "$BUILD/exe_HW_sim"

  for MODE in C_PREP C2_DSTART C2_DSTART_DRAIN C_SW C4_PINGPONG C4_INSTR C4_STRESS; do
    ELF="$WT_ROOT/elf/roof_${IMG}_p${P}_$MODE.elf"
    LOG="$LOGS/run_${IMG}p${P}_$MODE.log"
    LIMIT=600; [ "$MODE" = C4_STRESS ] && LIMIT=7200
    echo "=== Running $LB MODE_$MODE ==="
    ( cd "$WT/sdk"
      ./piccolo-clang -O2 examples/window_poc_roofline.c \
        -DWIN_IMG="$IMG" -DWIN_K=3 -DWIN_P="$P" -D"MODE_$MODE" -o "$ELF"
    ) > "$LOG" 2>&1 || { echo "COMPILE FAIL $LOG"; exit 1; }
    guard "$LIMIT" "$WT/sdk/piccolo-run" "$ELF" >> "$LOG" 2>&1 || true
    grep -q "ROOF: .*golden=PASS" "$LOG" || { echo "RUN FAIL $LOG"; exit 1; }
  done
done
