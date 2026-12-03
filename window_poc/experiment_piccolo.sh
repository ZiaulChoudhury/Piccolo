#!/usr/bin/env bash
# Same matrix as LineBuffer/paper_code/experiment.sh — through Piccolo Verilator.
set -euo pipefail

IMG_LIST=(128 256)
KERNEL_LIST=(3 5)
PARALLELISM_LIST=(8 16 32)

ROOT="$(cd "$(dirname "$0")" && pwd)"
CSV_FILE="$ROOT/results_piccolo.csv"

echo "IMG;KERNEL;PARALLELISM;RESULT" > "$CSV_FILE"

for IMG in "${IMG_LIST[@]}"; do
  for KERNEL in "${KERNEL_LIST[@]}"; do
    for PARALLELISM in "${PARALLELISM_LIST[@]}"; do
      echo "--------------------------------------------------"
      echo "Running Piccolo IMG=$IMG KERNEL=$KERNEL PAR=$PARALLELISM"
      echo "--------------------------------------------------"

      if "$ROOT/testbench_piccolo.sh" "$IMG" "$KERNEL" "$PARALLELISM"; then
        RESULT=PASS
      else
        RESULT=FAIL
      fi

      echo "${IMG};${KERNEL};${PARALLELISM};${RESULT}" >> "$CSV_FILE"
      echo "Result: $RESULT"
      echo ""
    done
  done
done

echo "All Piccolo experiments complete. Results saved in $CSV_FILE"
cat "$CSV_FILE"
