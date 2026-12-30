cd "$WT_ROOT/wt_main_fix"
B="$PWD/builds/RV32ACIMU_Piccolo_verilator"; export PICCOLO_BUILD="$B"
mkdir -p "$WT_ROOT/results/logs/gate9"
for IMG in 16 128; do
  LB="lb_${IMG}x${IMG}_k3_p8"
  for MODE in scalar vector; do
    ( cd "$B" && make full_clean && make WINDOW_LB="$LB" LPACE=0 WIN_DRAIN_MODE=$MODE compile \
      && rm -rf obj_dir exe_HW_sim && make WINDOW_LB="$LB" LPACE=0 WIN_DRAIN_MODE=$MODE simulator ) \
      > "$WT_ROOT/results/logs/gate9/build_${IMG}_$MODE.log" 2>&1 || { echo "BUILD FAIL"; break 2; }
    EXTRA=""; [ "$MODE" = vector ] && EXTRA="-DWIN_DRAIN_VECTOR"
    ( cd sdk && ./piccolo-clang -O2 examples/window_poc_drain.c -DWIN_IMG=$IMG -DWIN_K=3 -DWIN_P=8 $EXTRA -o "$WT_ROOT/elf/g9.elf" \
      && ./piccolo-run "$WT_ROOT/elf/g9.elf" ) > "$WT_ROOT/results/logs/gate9/run_${IMG}_$MODE.log" 2>&1
    grep -q "GOLDEN PASS" "$WT_ROOT/results/logs/gate9/run_${IMG}_$MODE.log" || { echo "GOLDEN FAIL"; break 2; }
    echo "$IMG $MODE: $(grep '^FRAME:' "$WT_ROOT/results/logs/gate9/run_${IMG}_$MODE.log" | tail -1)"
  done
done
