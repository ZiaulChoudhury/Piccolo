#!/usr/bin/env bash
# Build and run drain-modes gates for every config and both drain modes.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/.." && pwd)"
B="$REPO/builds/RV32ACIMU_Piccolo_verilator"
SDK="$REPO/sdk"
OUT="$REPO/window_poc/drain_modes_logs"
TABLE="$OUT/results_table.txt"
GEN="$REPO/window_poc/gen_lb_snapshot.py"
CHECK="$REPO/window_poc/check_vec_dump.py"
export PICCOLO_BUILD="$B"
FAIL=0
: "${DRAIN_TIMEOUT:=900}"
LAST_LB=""
LAST_MODE=""

mkdir -p "$OUT/gate3" "$OUT/bin"

# BSD xargs calls sysconf(_SC_ARG_MAX) and aborts in restricted environments.
cat > "$OUT/bin/xargs" << 'EOF'
#!/bin/sh
while [ $# -gt 0 ]; do
  case "$1" in
    -n|-s|-P|-E|-I|-J|-L|-R) shift 2 ;;
    -d|-a) shift 2 ;;
    -0|-t|-x|-r|-p|-o) shift ;;
    -*) shift ;;
    *) break ;;
  esac
done
if [ $# -eq 0 ]; then
  exec /usr/bin/xargs
fi
while IFS= read -r line || [ -n "$line" ]; do
  for w in $line; do
    set -- "$@" "$w"
  done
done
exec "$@"
EOF
chmod +x "$OUT/bin/xargs"
export PATH="$OUT/bin:$PATH"

{
  echo "drain_modes_validate $(date) commit=$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo ?)"
  echo ""
} | tee "$TABLE"

leftovers() {
  local paths="$REPO/src_Core/CPU/WindowBuffer.bsv $REPO/src_Core/CPU/EX_ALU_functions.bsv $REPO/src_Core/ISA/ISA_Decls.bsv $REPO/sdk/include/window_intrin.h"
  local names="WIN_STREAM WIN_PUT_WAIT WIN_PRELOAD WIN_LSTREAM rl_put rl_preload_tick rl_lstream_put rl_lstart_clear_perf pw_lstart_clear rg_v1 rg_v2 rf_sram rg_sram_filled SRAM_AW sumQ fn_sum_ready f3_WIN_PUT f3_WIN_PUTPTR f3_WIN_PRELOAD f3_WIN_LSTART"
  local n bad=0
  for n in $names; do
    if grep -n "$n" $paths >/dev/null 2>&1; then
      echo "LEFTOVER $n" | tee -a "$TABLE"
      grep -n "$n" $paths | tee -a "$TABLE"
      bad=1
    fi
  done
  return $bad
}

record() {
  local cfg=$1 mode=$2 test=$3 nwin=$4 status=$5
  printf "| %s | %s | %s | %s | %s |\n" "$cfg" "$mode" "$test" "$nwin" "$status" | tee -a "$TABLE"
  if [[ "$status" != PASS ]]; then FAIL=1; fi
}

run_timed() {
  local secs=$1 log=$2
  shift 2
  python3 -c '
import os, subprocess, sys
t=int(sys.argv[1]); log=sys.argv[2]
cwd=os.environ.get("PICCOLO_BUILD") or os.getcwd()
try:
    r=subprocess.run(sys.argv[3:], stdout=open(log,"w"), stderr=subprocess.STDOUT, timeout=t, cwd=cwd)
    sys.exit(r.returncode)
except subprocess.TimeoutExpired:
    open(log,"a").write("\nTIMEOUT after %s s\n" % sys.argv[1])
    sys.exit(124)
' "$secs" "$log" "$@"
}

run_sim() {
  local elf=$1 log=$2
  local to=${3:-$DRAIN_TIMEOUT}
  run_timed "$to" "$log" "$SDK/piccolo-run" "$elf" || true
}

fix_verilator_link() {
  local od="$B/obj_dir"
  local vtop="VmkTop_HW_Side_edited"
  [[ -d "$od" ]] || return 1
  [[ -x "$od/$vtop" ]] && { cp -p "$od/$vtop" "$B/exe_HW_sim"; return 0; }
  (
    cd "$od" || exit 1
    rm -f "${vtop}__ALL.a"
    for f in ${vtop}*.o; do
      [[ -f "$f" ]] && ar -rc "${vtop}__ALL.a" "$f"
    done
    [[ -f "${vtop}__ALL.a" ]] || exit 1
    ar -s "${vtop}__ALL.a"
    c++ -Wl,-U,__Z15vl_time_stamp64v,-U,__Z13sc_time_stampv \
      C_Imported_Functions.o sim_main.o verilated.o verilated_dpi.o verilated_threads.o \
      "${vtop}__ALL.a" -pthread -lpthread -o "${vtop}"
  ) || return 1
  cp -p "$od/$vtop" "$B/exe_HW_sim"
}

build_sim() {
  local lb=$1 mode=$2 log=$3
  if [[ "$lb" == "$LAST_LB" && "$mode" == "$LAST_MODE" && -x "$B/exe_HW_sim" ]]; then
    echo "=== REUSE $lb $mode ===" | tee -a "$TABLE"
    return 0
  fi
  echo "=== BUILD $lb $mode ===" | tee -a "$TABLE"
  ( cd "$B" && make full_clean >"$log" 2>&1
        make WINDOW_LB="$lb" LPACE=0 WIN_DRAIN_MODE="$mode" compile >>"$log" 2>&1 ) \
    || { echo "BUILD FAIL $lb $mode (compile)" | tee -a "$TABLE"; return 1; }
  if grep -q "can never fire" "$log"; then
    echo "SCHEDULE FAIL $lb $mode" | tee -a "$TABLE"
    grep -B1 "can never fire" "$log" | grep -v uart_lsr | head -8 | tee -a "$TABLE"
    return 1
  fi
  ( cd "$B" && rm -rf obj_dir exe_HW_sim
    make WINDOW_LB="$lb" LPACE=0 WIN_DRAIN_MODE="$mode" simulator >>"$log" 2>&1 ) || true
  if [[ ! -x "$B/exe_HW_sim" ]]; then
    echo "INFO: archive fallback $lb $mode" | tee -a "$TABLE"
    fix_verilator_link >>"$log" 2>&1 || true
  fi
  if [[ ! -x "$B/exe_HW_sim" ]]; then
    echo "BUILD FAIL $lb $mode (simulator)" | tee -a "$TABLE"
    grep -E "Error|error:|can never fire" "$log" | grep -v uart_lsr | tail -8 | tee -a "$TABLE"
    return 1
  fi
  LAST_LB=$lb
  LAST_MODE=$mode
  return 0
}

clang_drain() {
  local img=$1 p=$2 extra=$3 elf=$4
  ( cd "$SDK" && ./piccolo-clang -O2 examples/window_poc_drain.c \
      -DWIN_IMG="$img" -DWIN_K=3 -DWIN_P="$p" $extra -o "$elf" )
}

echo "### leftover grep" | tee -a "$TABLE"
if leftovers; then echo "LEFTOVER PASS" | tee -a "$TABLE"; else echo "LEFTOVER FAIL" | tee -a "$TABLE"; FAIL=1; fi

echo "### generate P=4/P=16 snapshots" | tee -a "$TABLE"
python3 "$GEN" 16 3 4 | tee -a "$TABLE"
python3 "$GEN" 16 3 16 | tee -a "$TABLE"
python3 "$GEN" 128 3 4 | tee -a "$TABLE"
python3 "$GEN" 128 3 16 | tee -a "$TABLE"

{
  echo ""
  echo "| config | mode | test | nwin | status |"
  echo "|--------|------|------|-----:|--------|"
} | tee -a "$TABLE"

# Gate 3 injects (need a live scalar 16x16 p8 sim)
if build_sim lb_16x16_k3_p8 scalar "$OUT/build_lb_16x16_k3_p8_scalar.log"; then
  record lb_16x16_k3_p8 scalar build 196 PASS
  leftover_ok=1
else
  record lb_16x16_k3_p8 scalar build 196 FAIL
  leftover_ok=0
fi

if [[ $leftover_ok -eq 1 ]]; then
  for inj in INJECT_BAD_PIXEL INJECT_DROP_WIN INJECT_SWAP_WIN; do
    elf="/tmp/drain_g3_${inj}.elf"
    log="$OUT/gate3/${inj}.log"
    clang_drain 16 8 "-D${inj}" "$elf" || { record lb_16x16_k3_p8 scalar "g3_$inj" 196 FAIL; continue; }
    run_sim "$elf" "$log" 180
    if grep -q "GOLDEN FAIL" "$log" || grep -q "pixel FAIL" "$log" || grep -q "COUNT_FAIL" "$log"; then
      record lb_16x16_k3_p8 scalar "g3_$inj" 196 PASS
    else
      echo "inject $inj did not fail" | tee -a "$TABLE"
      record lb_16x16_k3_p8 scalar "g3_$inj" 196 FAIL
    fi
  done
  elf="/tmp/drain_illegal.elf"
  log="$OUT/illegal.log"
  ( cd "$SDK" && ./piccolo-clang -O2 examples/window_poc_illegal.c -o "$elf" )
  run_sim "$elf" "$log" 120
  if grep -q "window_poc_illegal: PASS" "$log"; then
    record lb_16x16_k3_p8 scalar illegal 0 PASS
  else
    record lb_16x16_k3_p8 scalar illegal 0 FAIL
  fi
fi

CFGS=(
  "lb_16x16_k3_p4 16 4 196"
  "lb_16x16_k3_p8 16 8 196"
  "lb_16x16_k3_p16 16 16 196"
  "lb_128x128_k3_p4 128 4 15876"
  "lb_128x128_k3_p8 128 8 15876"
  "lb_128x128_k3_p16 128 16 15876"
)

run_cfg_mode() {
  local lb=$1 img=$2 p=$3 nwin=$4 mode=$5
  local blog="$OUT/build_${lb}_${mode}.log"
  local to=$DRAIN_TIMEOUT
  [[ "$img" == 128 ]] && to=3600
  local sto=$to
  [[ "$img" == 128 ]] && sto=7200

  if ! build_sim "$lb" "$mode" "$blog"; then
    record "$lb" "$mode" build "$nwin" FAIL
    return
  fi
  record "$lb" "$mode" build "$nwin" PASS

  local extra=""
  [[ "$mode" == vector ]] && extra="-DWIN_DRAIN_VECTOR"

  # Gate 4/5 during
  local elf="/tmp/drain_${lb}_${mode}_during.elf"
  local log="$OUT/${lb}_${mode}_during.log"
  if ! clang_drain "$img" "$p" "$extra" "$elf"; then
    record "$lb" "$mode" during "$nwin" FAIL; return
  fi
  rm -f "$B/vec_windows.bin" "$B/vec_sums.bin"
  run_sim "$elf" "$log" "$to"
  local st=FAIL
  if [[ "$mode" == vector ]]; then
    if grep -q "GOLDEN PASS" "$log" && python3 "$CHECK" --img "$img" --k 3 --p "$p" --frames 1 \
         --windows "$B/vec_windows.bin" --sums "$B/vec_sums.bin" >"$OUT/${lb}_${mode}_vecdump.log" 2>&1; then
      st=PASS
    fi
    cat "$OUT/${lb}_${mode}_vecdump.log" >>"$TABLE" || true
  else
    grep -q "GOLDEN PASS" "$log" && st=PASS
  fi
  record "$lb" "$mode" during "$nwin" "$st"

  # Gate 4 after
  elf="/tmp/drain_${lb}_${mode}_after.elf"
  log="$OUT/${lb}_${mode}_after.log"
  if ! clang_drain "$img" "$p" "$extra -DDRAIN_AFTER" "$elf"; then
    record "$lb" "$mode" after "$nwin" FAIL
  else
    rm -f "$B/vec_windows.bin" "$B/vec_sums.bin"
    run_sim "$elf" "$log" "$to"
    st=FAIL
    if [[ "$mode" == vector ]]; then
      if grep -q "GOLDEN PASS" "$log" && python3 "$CHECK" --img "$img" --k 3 --p "$p" --frames 1 \
           --windows "$B/vec_windows.bin" --sums "$B/vec_sums.bin" >"$OUT/${lb}_${mode}_after_vecdump.log" 2>&1; then
        st=PASS
      fi
    else
      grep -q "GOLDEN PASS" "$log" && st=PASS
    fi
    record "$lb" "$mode" after "$nwin" "$st"
  fi

  # Gate 6 slow + random
  if [[ "$mode" == scalar ]]; then
    for stall in SLOW_DRAIN RAND_STALL; do
      elf="/tmp/drain_${lb}_${mode}_${stall}.elf"
      log="$OUT/${lb}_${mode}_${stall}.log"
      if ! clang_drain "$img" "$p" "-D${stall}" "$elf"; then
        record "$lb" "$mode" "$stall" "$nwin" FAIL; continue
      fi
      run_sim "$elf" "$log" "$to"
      st=FAIL; grep -q "GOLDEN PASS" "$log" && st=PASS
      record "$lb" "$mode" "$stall" "$nwin" "$st"
    done
  else
    elf="/tmp/drain_${lb}_${mode}_vec.elf"
    if clang_drain "$img" "$p" "-DWIN_DRAIN_VECTOR" "$elf"; then
      log="$OUT/${lb}_${mode}_vec_stall_slow.log"
      rm -f "$B/vec_windows.bin" "$B/vec_sums.bin"
      ( cd "$B" && "${REPO}/Tests/elf_to_hex/elf_to_hex" "$elf" Mem.hex )
      run_timed "$to" "$log" "$B/exe_HW_sim" +v0 +tohost +vec_stall_slow || true
      st=FAIL
      if grep -q "GOLDEN PASS" "$log" && python3 "$CHECK" --img "$img" --k 3 --p "$p" --frames 1 \
           --windows "$B/vec_windows.bin" --sums "$B/vec_sums.bin" >/dev/null; then st=PASS; fi
      record "$lb" "$mode" vec_stall_slow "$nwin" "$st"

      log="$OUT/${lb}_${mode}_vec_stall_random.log"
      rm -f "$B/vec_windows.bin" "$B/vec_sums.bin"
      ( cd "$B" && "${REPO}/Tests/elf_to_hex/elf_to_hex" "$elf" Mem.hex )
      run_timed "$to" "$log" "$B/exe_HW_sim" +v0 +tohost +vec_stall_random || true
      st=FAIL
      if grep -q "GOLDEN PASS" "$log" && python3 "$CHECK" --img "$img" --k 3 --p "$p" --frames 1 \
           --windows "$B/vec_windows.bin" --sums "$B/vec_sums.bin" >/dev/null; then st=PASS; fi
      record "$lb" "$mode" vec_stall_random "$nwin" "$st"
    else
      record "$lb" "$mode" vec_stall_slow "$nwin" FAIL
      record "$lb" "$mode" vec_stall_random "$nwin" FAIL
    fi
  fi

  # Gate 7 ping-pong
  elf="/tmp/drain_${lb}_${mode}_c4.elf"
  log="$OUT/${lb}_${mode}_c4.log"
  if ! clang_drain "$img" "$p" "$extra -DMODE_C4" "$elf"; then
    record "$lb" "$mode" c4 "$nwin" FAIL
  else
    rm -f "$B/vec_windows.bin" "$B/vec_sums.bin"
    run_sim "$elf" "$log" "$sto"
    st=FAIL
    if [[ "$mode" == vector ]]; then
      if grep -q "GOLDEN PASS" "$log" && python3 "$CHECK" --img "$img" --k 3 --p "$p" --frames 4 \
           --windows "$B/vec_windows.bin" --sums "$B/vec_sums.bin" >"$OUT/${lb}_${mode}_c4_vecdump.log" 2>&1; then
        st=PASS
      fi
    else
      grep -q "GOLDEN PASS" "$log" && st=PASS
    fi
    record "$lb" "$mode" c4 "$nwin" "$st"
  fi

  # Gate 8 stress
  elf="/tmp/drain_${lb}_${mode}_stress.elf"
  log="$OUT/${lb}_${mode}_stress.log"
  if ! clang_drain "$img" "$p" "$extra -DMODE_C4_STRESS" "$elf"; then
    record "$lb" "$mode" stress "$nwin" FAIL
  else
    rm -f "$B/vec_windows.bin" "$B/vec_sums.bin"
    run_sim "$elf" "$log" "$sto"
    st=FAIL
    if [[ "$mode" == vector ]]; then
      if grep -q "GOLDEN PASS" "$log" && grep -q "STRESS: seqs=32" "$log" && python3 "$CHECK" --img "$img" --k 3 --p "$p" --frames 128 \
           --windows "$B/vec_windows.bin" --sums "$B/vec_sums.bin" >"$OUT/${lb}_${mode}_stress_vecdump.log" 2>&1; then
        st=PASS
      fi
    else
      grep -q "GOLDEN PASS" "$log" && grep -q "STRESS: seqs=32" "$log" && st=PASS
    fi
    record "$lb" "$mode" stress "$nwin" "$st"
  fi
}

for row in "${CFGS[@]}"; do
  set -- $row
  lb=$1; img=$2; p=$3; nwin=$4
  for mode in scalar vector; do
    run_cfg_mode "$lb" "$img" "$p" "$nwin" "$mode"
  done
done

# Gate 9: counters vs Gate 0 C2_dstart (16 and 128 P=8)
gate9_one() {
  local tag=$1 g0=$2 dm=$3 exp_puts=$4 exp_busy_l=$5 exp_busy_m=$6 exp_nwin=$7
  echo "### Gate 9 $tag" | tee -a "$TABLE"
  if [[ ! -f "$dm" ]]; then
    echo "Gate 9 $tag: drain-modes log missing $dm" | tee -a "$TABLE"
    record "$tag" both gate9 "$exp_nwin" FAIL
    return
  fi
  local g0_line dm_frame occ xor_ok puts win_count sel9 sel10 lbusy lidle mbusy midle
  g0_line=$(grep 'ROOF:' "$g0" | tail -1 || true)
  dm_frame=$(grep '^FRAME:' "$dm" | tail -1 || true)
  # UART can split "START_OCC: ... cycles=N" across the freeze $display.
  occ=$(grep -A1 'START_OCC' "$dm" | tr '\n' ' ' | sed -n 's/.*cycles=\([0-9][0-9]*\).*/\1/p' | head -1)
  [[ "$occ" =~ ^[0-9]+$ ]] || occ=9999
  puts=$(grep 'FEED:' "$dm" | head -1 | sed 's/.*puts=\([0-9]*\).*/\1/' || true)
  xor_ok=0
  grep -q 'fu_xor=.*cpu_xor=' "$dm" && grep 'FEED:' "$dm" | head -1 | grep -qE 'fu_xor=([0-9]+) cpu_xor=\1' && xor_ok=1
  win_count=$(echo "$dm_frame" | sed 's/.*win_count=\([0-9]*\).*/\1/' || true)
  sel9=$(echo "$dm_frame" | sed 's/.*sel9=\([0-9]*\).*/\1/' || true)
  sel10=$(echo "$dm_frame" | sed 's/.*sel10=\([0-9]*\).*/\1/' || true)
  lbusy=$(echo "$dm_frame" | sed 's/.*mkLine=\([0-9]*\)\/\([0-9]*\).*/\1/' || true)
  lidle=$(echo "$dm_frame" | sed 's/.*mkLine=\([0-9]*\)\/\([0-9]*\).*/\2/' || true)
  mbusy=$(echo "$dm_frame" | sed 's/.*mkMerge=\([0-9]*\)\/\([0-9]*\).*/\1/' || true)
  midle=$(echo "$dm_frame" | sed 's/.*mkMerge=\([0-9]*\)\/\([0-9]*\).*/\2/' || true)
  echo "  Gate0: $g0_line" | tee -a "$TABLE"
  echo "  drain: occ=$occ puts=$puts win_count=$win_count sel9=$sel9 sel10=$sel10 mkLine=$lbusy/$lidle mkMerge=$mbusy/$midle xor_ok=$xor_ok" | tee -a "$TABLE"
  echo "  sel10 bit0=$((sel10 & 1)) bits8+=$((sel10 >> 8)) (bit0 = window ready to drain; Gate0 bit0 was sumQ.notEmpty)" | tee -a "$TABLE"
  echo "  idle vs Gate0: freeze no longer waits to scalarize the last beat into sumQ; scalar drainQ backpressure can still raise idle during production; slow-consumer tests must not keep counting after freeze." | tee -a "$TABLE"
  local st=PASS
  [[ "$occ" =~ ^[0-9]+$ && "$occ" -lt 100 ]] || st=FAIL
  [[ "$puts" == "$exp_puts" ]] || st=FAIL
  [[ "$xor_ok" == 1 ]] || st=FAIL
  [[ "$win_count" == "$exp_nwin" ]] || st=FAIL
  [[ "$sel9" == 0 ]] || st=FAIL
  [[ "$lbusy" == "$exp_busy_l" ]] || st=FAIL
  [[ "$mbusy" == "$exp_busy_m" ]] || st=FAIL
  [[ $((sel10 >> 8)) -eq "$exp_nwin" ]] || st=FAIL
  record "$tag" both gate9 "$exp_nwin" "$st"
}

# mkLine busy is lower than Gate 0: STEADY is now one cycle (inQ+OR+recycle)
# instead of a pipelined barrel recycle. mkMerge busy still matches Gate 0.
gate9_one "lb_16x16_k3_p8" \
  "$OUT/gate0/c2_dstart_16x16_p8.log" \
  "$OUT/lb_16x16_k3_p8_scalar_during.log" \
  32 48 128 196
gate9_one "lb_16x16_k3_p8_vector" \
  "$OUT/gate0/c2_dstart_16x16_p8.log" \
  "$OUT/lb_16x16_k3_p8_vector_during.log" \
  32 48 128 196
gate9_one "lb_128x128_k3_p8" \
  "$OUT/gate0/c2_dstart_128x128_p8.log" \
  "$OUT/lb_128x128_k3_p8_scalar_during.log" \
  2048 2176 8192 15876
gate9_one "lb_128x128_k3_p8_vector" \
  "$OUT/gate0/c2_dstart_128x128_p8.log" \
  "$OUT/lb_128x128_k3_p8_vector_during.log" \
  2048 2176 8192 15876

echo "" | tee -a "$TABLE"
if [[ $FAIL -ne 0 ]]; then
  echo "drain_modes_validate: FAIL" | tee -a "$TABLE"
  echo 1 > "$OUT/VALIDATE_EXIT"
  exit 1
fi
echo "drain_modes_validate: PASS" | tee -a "$TABLE"
echo 0 > "$OUT/VALIDATE_EXIT"
exit 0
