#!/usr/bin/env bash
# E7 (LPACE=12) vs E8 (LPACE=0) on same RTL — golden via window_poc_e8.c
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
B="$REPO/builds/RV32ACIMU_Piccolo_verilator"
SDK="$REPO/sdk"
OUT="$REPO/window_poc/e8_validate_results.txt"
: > "$OUT"

sram_kb() {
  local aw=$1
  awk -v a="$aw" 'BEGIN { printf "%.1f", (2^a) * 8 / 1024 }'
}

build_run() {
  local tag=$1 lb=$2 lp=$3 img=$4 nwin=$5 p=$6
  local log="$REPO/window_poc/e8_build_${tag}.log"
  local rlog="$REPO/window_poc/e8_run_${tag}.log"
  # lp="-" → default LPACE from params (E8 unpaced 0). Avoid empty arrays: macOS bash 3.2 + set -u.
  local extra=""
  [[ "$lp" != "-" ]] && extra="LPACE=$lp"
  echo "=== BUILD $tag ($lb LPACE=$lp) ===" | tee -a "$OUT"
  ( cd "$B" && make full_clean >"$log" 2>&1
        make WINDOW_LB="$lb" $extra compile >>"$log" 2>&1
        rm -rf obj_dir exe_HW_sim
        make WINDOW_LB="$lb" $extra simulator >>"$log" 2>&1 ) \
    || { echo "BUILD FAIL $tag"; grep -m8 -E "^Error|error:" "$log" | tee -a "$OUT"; return 1; }
  if grep -q "can never fire" "$log"; then
    echo "SCHEDULE FAIL $tag" | tee -a "$OUT"
    grep -B1 "can never fire" "$log" | grep -v uart_lsr | head -8 | tee -a "$OUT"
    return 1
  fi
  ( cd "$SDK" && ./piccolo-clang "examples/window_poc_e8.c" \
      -DWIN_IMG="$img" -DWIN_K=3 -DWIN_P="$p" -o "/tmp/e8_${tag}.elf" >>"$log" 2>&1 \
      && ./piccolo-run "/tmp/e8_${tag}.elf" ) >"$rlog" 2>&1 || true
  grep -E "E8:|GOLDEN|FAIL|STALL|froze|PASS" "$rlog" | tee -a "$OUT"
  local aw
  aw=$(grep '#define SRAM_AW' "$REPO/window_poc/$lb/params.bsvh" 2>/dev/null | awk '{print $3}')
  [[ -z "$aw" ]] && aw=6
  echo "tag=$tag img=${img} LPACE=$lp SRAM_KB=$(sram_kb "$aw") log=$rlog" >>"$OUT"
}

print_row() {
  local tag=$1 rlog="$REPO/window_poc/e8_run_${tag}.log"
  if [[ ! -f "$rlog" ]]; then echo "$tag: no run log"; return; fi
  local lb lbusy lidle mbusy midle hostcy pass img=16 p=8 nwin=196
  case $tag in
    *128*) img=128; nwin=15876; p=8 ;;
  esac
  lbusy=$(grep 'mkLine  busy=' "$rlog" | tail -1 | sed 's/.*busy=\([0-9]*\).*/\1/' || true)
  lidle=$(grep 'mkLine  busy=' "$rlog" | tail -1 | sed 's/.*idle=\([0-9]*\).*/\1/' || true)
  mbusy=$(grep 'mkMerge busy=' "$rlog" | tail -1 | sed 's/.*busy=\([0-9]*\).*/\1/' || true)
  midle=$(grep 'mkMerge busy=' "$rlog" | tail -1 | sed 's/.*idle=\([0-9]*\).*/\1/' || true)
  hostcy=$(grep 'host lstart cy=' "$rlog" | tail -1 | sed 's/.*cy=\([0-9]*\).*/\1/' || true)
  lbusy=${lbusy:-0}; lidle=${lidle:-0}; mbusy=${mbusy:-0}; midle=${midle:-0}; hostcy=${hostcy:-0}
  if grep -q 'GOLDEN PASS' "$rlog"; then pass=PASS; else pass=FAIL; fi
  local ln=$((lbusy + lidle)) mn=$((mbusy + midle))
  local eff_x10=0
  [[ "$ln" -gt 0 ]] && eff_x10=$((nwin * 1000 / (ln * p)))
  printf "| %s | %s | %d | %d | %d | %d | %d | %d | %d | %s | %d.%d%% |\n" \
    "$tag" "$pass" "$lbusy" "$lidle" "$ln" "$mbusy" "$midle" "$mn" "$hostcy" "-" \
    $((eff_x10/10)) $((eff_x10%10)) | tee -a "$OUT"
}

echo "E8 validation $(date)" | tee -a "$OUT"

build_run E8a_16   lb_16x16_k3_p8   -  16  196 8 || true
build_run E7a_16   lb_16x16_k3_p8   12 16  196 8 || true
build_run E8b_128  lb_128x128_k3_p8 -  128 15876 8 || true
build_run E7b_128  lb_128x128_k3_p8 12 128 15876 8 || true

{
  echo ""
  echo "| run | golden | Lbusy | Lidle | L_N | Mbusy | Midle | M_N | host_lstart_cy | SRAM | eff% |"
  echo "|-----|--------|------:|------:|----:|------:|------:|----:|---------------:|------|-----:|"
  for t in E7a_16 E8a_16 E7b_128 E8b_128; do print_row "$t"; done
} | tee -a "$OUT"