#!/usr/bin/env bash
# Validate the K=3 P=4 entry inside Piccolo (step 4 of the brief).
#
# Builds the SoC with the cleaned buffer, runs sdk/examples/window_poc_quick.c,
# runs it again with an injected fault that must be caught, and keeps the
# Verilog that ran in wb_area/build/soc_rtl for flow.py --soc. The files the
# build changes under builds/ are restored at the end.
set -euo pipefail
unset ARGV0
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(dirname "$HERE")
SOC=$REPO/builds/RV32ACIMU_Piccolo_verilator
ENTRY=$HERE/entries/3_4
OUT=$HERE/build/soc
LOG=$ENTRY/soc_validation.txt
PYTHON=${PYTHON:-python3}
LB=../wb_area/entries/3_4/src

if [ -n "$(git -C "$REPO" status --porcelain -- builds)" ]; then
   echo "builds/ has local changes; commit or restore them first" >&2; exit 2
fi
restore () { git -C "$REPO" checkout -q -- builds; git -C "$REPO" clean -fdxq -- builds; }
trap restore EXIT

rm -rf "$OUT" "$HERE/build/soc_rtl"; mkdir -p "$OUT" "$HERE/build/soc_rtl" "$ENTRY"
"$PYTHON" "$HERE/gen_clean.py" 3 4 --width 2048 --out "$ENTRY/src"

echo "building the SoC"
make -C "$SOC" full_clean                               > "$OUT/clean.txt" 2>&1
make -C "$SOC" WINDOW_LB=$LB LPACE=0 compile            > "$OUT/compile.txt" 2>&1
rm -rf "$SOC/obj_dir" "$SOC/exe_HW_sim"
make -C "$SOC" WINDOW_LB=$LB LPACE=0 simulator          > "$OUT/simulator.txt" 2>&1

{
   echo "K=3 P=4 W=2048 inside Piccolo, $(verilator --version | cut -d' ' -f1,2)"
   echo
   if grep -q "can never fire" "$OUT/compile.txt"; then
      grep -B2 "can never fire" "$OUT/compile.txt"; echo "FAIL: a rule can never fire"
   else
      echo "PASS no rule in the SoC is reported as unable to fire"
   fi
} > "$LOG"

for fault in "" -DINJECT_BAD_PIXEL; do
   (cd "$REPO/sdk"
    ./piccolo-clang -O2 -DWIN_W=2048 -DWIN_K=3 -DWIN_P=4 $fault \
       examples/window_poc_quick.c -o "$OUT/quick$fault.elf"
    timeout 1800 ./piccolo-run "$OUT/quick$fault.elf") > "$OUT/run$fault.txt" 2>&1 || true
   { echo; echo "--- window_poc_quick.c $fault"
     grep -E "^(QUICK|STAT|MISMATCH|window_poc_quick)" "$OUT/run$fault.txt" || true; } >> "$LOG"
done

for f in mkLine.v mkMerge.v; do cp "$SOC/Verilog_RTL/$f" "$HERE/build/soc_rtl/"; done
cp "$REPO/src_bsc_lib_RTL/BRAM2.v" "$HERE/build/soc_rtl/"
{ echo; echo "--- how mkWindowBuffer.v of this build joins mkLine (px) and mkMerge (mx)"
  grep -E '^  mk(Line px|Merge mx)\(|CAN_FIRE_RL_rl_line_to_merge = |assign (px[$]EN_get|mx[$]EN_put|mx[$]put_datas) = ' \
     "$SOC/Verilog_RTL/mkWindowBuffer.v"
  echo; echo "--- SHA-256 of the sources and of the Verilog that ran"
  (cd "$ENTRY/src" && sha256sum params.bsvh linebuffer.bsv merger.bsv)
  (cd "$HERE/build/soc_rtl" && sha256sum BRAM2.v mkLine.v mkMerge.v); echo; } >> "$LOG"

if ! grep -q "^FAIL" "$LOG" \
   && grep -q "GOLDEN PASS" "$OUT/run.txt" && ! grep -q "GOLDEN FAIL" "$OUT/run.txt" \
   && grep -q "GOLDEN FAIL" "$OUT/run-DINJECT_BAD_PIXEL.txt"; then
   echo "SOC VALIDATION PASS" | tee -a "$LOG"
else
   echo "SOC VALIDATION FAIL" | tee -a "$LOG"; exit 1
fi
