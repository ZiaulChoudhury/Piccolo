#!/usr/bin/env bash
# Build + run one Piccolo matrix config: IMG K P
set -euo pipefail

if [ $# -ne 3 ]; then
  echo "Usage: $0 <IMG> <KERNEL> <PARALLELISM>"
  exit 1
fi

IMG=$1
KERNEL=$2
PARALLELISM=$3
LB="lb_${IMG}x${IMG}_k${KERNEL}_p${PARALLELISM}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SDK="$ROOT/sdk"
BUILD="$ROOT/builds/RV32ACIMU_Piccolo_verilator"
ELF="$SDK/examples/matrix_${IMG}_${KERNEL}_${PARALLELISM}.elf"
LOG="$ROOT/window_poc/last_run.log"

echo "== gen snapshot $LB =="
python3 "$ROOT/window_poc/gen_lb_snapshot.py" "$IMG" "$KERNEL" "$PARALLELISM"

echo "== bsc compile WINDOW_LB=$LB =="
cd "$BUILD"
# Synthesized mkBarrelR/mkLine widths are frozen per build_dir — clean when LB changes.
make full_clean
make WINDOW_LB="$LB" compile

echo "== verilator simulator =="
rm -rf obj_dir exe_HW_sim
make WINDOW_LB="$LB" simulator

echo "== host clang =="
cd "$SDK"
./piccolo-clang "examples/window_poc_matrix.c" \
  -DWIN_IMG="$IMG" -DWIN_K="$KERNEL" -DWIN_P="$PARALLELISM" \
  -o "$ELF"

echo "== simulate =="
./piccolo-run "$ELF" 2>&1 | tee "$LOG"
grep -q "GOLDEN PASS" "$LOG"
