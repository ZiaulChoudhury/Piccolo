#!/usr/bin/env bash
# Standalone mkLine/mkMerge Bluesim suite (baseline and fixed schedules).
# Usage:
#   window_poc/run_tb_line_merge.sh                 # full suite -> tb_line_merge_ii/
#   window_poc/run_tb_line_merge.sh W H K P         # one config -> tb_line_merge_ii/single/
#   JOBS=4 window_poc/run_tb_line_merge.sh
set -euo pipefail
WP="$(cd "$(dirname "$0")" && pwd)"
if [[ $# -ne 0 && $# -ne 4 ]]; then
  echo "Usage: $0 [W H K P]" >&2
  exit 2
fi
args=()
if [[ -n "${JOBS:-}" ]]; then args=(-j "$JOBS"); fi
export PYTHONDONTWRITEBYTECODE=1
exec python3 "$WP/tb_line_merge_suite.py" ${args[@]+"${args[@]}"} "$@"
