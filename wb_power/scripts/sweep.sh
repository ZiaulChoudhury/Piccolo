#!/usr/bin/env bash
# Build and validate the reconfigurable core for one P (Section 8.2 of the brief).
# usage: sweep.sh <P>     from the repository root. One at a time: it uses builds/.
set -euo pipefail
P=$1
SOC=builds/RV32ACIMU_Piccolo_verilator
B=wb_power/builds/reconf_p$P
ROOT=$PWD
restore () { git checkout -q -- $SOC/Verilog_RTL; git clean -fdxq -- builds; }
trap restore EXIT
python3 wb_power/scripts/make_sweep.py $P
mkdir -p $B
make -C $SOC full_clean > /dev/null
make -C $SOC WINDOW_LB=../wb_power/p_sweep/src_p$P LPACE=0 compile > $B/compile.log 2>&1
if grep 'can never fire' $B/compile.log; then echo "FAIL: a rule can never fire" | tee $B/validation.txt; exit 1; fi
rm -rf $SOC/obj_dir $SOC/exe_HW_sim
make -C $SOC WINDOW_LB=../wb_power/p_sweep/src_p$P LPACE=0 simulator > $B/verilator.log 2>&1
python3 wb_power/scripts/collect.py $B
cp $SOC/exe_HW_sim wb_power/p_sweep/sim_p$P
restore; trap - EXIT

V=$ROOT/$B/validation.txt; R=$ROOT/wb_power/sim/run_p$P; SIM=$ROOT/wb_power/p_sweep/sim_p$P
rm -rf "$R"; mkdir -p "$R"; ok=1
echo "reconf_p$P: no rule is reported as unable to fire" > "$V"
sim () { mkdir -p "$R/$1"; (cd "$R/$1" && python3 $ROOT/wb_power/scripts/elf_to_hex.py "$2" Mem.hex && timeout 3000 $SIM +v0 +tohost) > "$R/$1.txt" 2>&1 || true; }
prog () {   # name, line it must print, compiler options
  local name=$1 want=$2; shift 2
  sdk/piccolo-clang -O2 "$@" wb_power/p_sweep/test_p$P.c -o "$R/$name.elf"
  sim "$name" "$R/$name.elf"
  echo "--- $name: must print $want" >> "$V"
  grep -E '^(MISMATCH|RECONF|[0-9]+ of [0-9]+ frames)' "$R/$name.txt" >> "$V" || true
  grep -qx "$want" "$R/$name.txt" || { echo "FAIL $name" >> "$V"; ok=0; }
}
prog all_k "RECONF PASS"
prog k9_w2048 "RECONF PASS" -DONE_K=9 -DONE_W=2048 -DONE_S=2
prog bad_pixel "RECONF FAIL" -DINJECT_BAD_PIXEL
n=0; good=0
for t in Tests/isa/*; do
  b=$(basename "$t"); [[ $b =~ ^rv32(ui|um|ua|uc|mi)-p-[A-Za-z0-9_]+$ ]] || continue
  n=$((n + 1)); sim "$b" "$ROOT/$t"
  if grep -q '^PASS' "$R/$b.txt" && ! grep -q '^FAIL' "$R/$b.txt"; then good=$((good + 1)); else echo "FAIL $b" >> "$V"; ok=0; fi
done
echo "--- standard ISA tests: $good of $n pass" >> "$V"
[ $ok = 1 ] && [ $n = 67 ] && echo "VALIDATION PASS" >> "$V" || { echo "VALIDATION FAIL" >> "$V"; exit 1; }
