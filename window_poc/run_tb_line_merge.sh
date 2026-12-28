#!/usr/bin/env bash
# Build + run standalone mkLine/mkMerge Bluesim TBs.
# Usage:
#   window_poc/run_tb_line_merge.sh
#   window_poc/run_tb_line_merge.sh 16 3 8
#   HEIGHT=12 window_poc/run_tb_line_merge.sh 16 3 8
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WP="$ROOT/window_poc"
LOGDIR="$WP/tb_line_merge_logs"
mkdir -p "$LOGDIR"

if [[ $# -eq 3 ]]; then
  CONFIGS=("$1 $2 $3")
else
  CONFIGS=(
    "16 3 8"
    "32 3 8"
    "64 3 8"
    "128 3 8"
    "32 5 8"
    "16 3 4"
    "16 3 16"
    "16 5 8"
    "32 3 4"
    "32 5 16"
    "64 5 8"
  )
fi

run_one() {
  local img=$1 k=$2 p=$3
  local height="${HEIGHT:-$img}"
  local lb="lb_${img}x${img}_k${k}_p${p}"
  local snap="$WP/$lb"
  local tag="$lb"
  if [[ "$height" != "$img" ]]; then
    tag="${lb}_h${height}"
  fi
  local bdir="$LOGDIR/${tag}_bdir"
  local sim="$LOGDIR/${tag}_bsim"
  local log="$LOGDIR/${tag}.log"

  if [[ ! -d "$snap" ]]; then
    python3 "$WP/gen_lb_snapshot.py" "$img" "$k" "$p"
  fi

  rm -rf "$bdir"
  mkdir -p "$bdir"

  echo "=== BUILD $tag ===" | tee "$log"
  if [[ "$height" != "$img" ]]; then
    bsc -sim -u -g mkTbLineMerge \
      -bdir "$bdir" -simdir "$bdir" \
      -p "$snap:$WP:%/Libraries" \
      -cpp -Xcpp -I"$snap" -Xcpp -DHEIGHT="$height" \
      "$WP/TbLineMerge.bsv" >>"$log" 2>&1
  else
    bsc -sim -u -g mkTbLineMerge \
      -bdir "$bdir" -simdir "$bdir" \
      -p "$snap:$WP:%/Libraries" \
      -cpp -Xcpp -I"$snap" \
      "$WP/TbLineMerge.bsv" >>"$log" 2>&1
  fi

  bsc -sim -e mkTbLineMerge -o "$sim" \
    -bdir "$bdir" -simdir "$bdir" \
    -p "$snap:$WP:%/Libraries" >>"$log" 2>&1

  echo "=== RUN $tag ===" | tee -a "$log"
  "$sim" >>"$log" 2>&1
  grep -E 'TB_RESULT|TB_TIMEOUT|MISMATCH|TB cfg' "$log" | tee -a "$LOGDIR/summary.txt"
}

: > "$LOGDIR/summary.txt"
for cfg in "${CONFIGS[@]}"; do
  # shellcheck disable=SC2086
  run_one $cfg
done

echo "=== SUMMARY ==="
cat "$LOGDIR/summary.txt"
