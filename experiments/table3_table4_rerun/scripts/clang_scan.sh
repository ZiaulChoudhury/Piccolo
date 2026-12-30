#!/bin/bash
# Which clang reproduces the unfixed numbers? Same simulators, only the compiler changes.
export HOME=/home/ziaulc USER=ziaulc LANG=en_US.UTF-8 PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin
source /wrk/xhdhdnobkup4/ziaulc/piccolo_tools/env_rerun.sh; source "$(dirname "$0")/env.sh"
S=$WT_ROOT/results/logs/gate/clang_scan; mkdir -p $S; B=builds/RV32ACIMU_Piccolo_verilator
cp $WT_ROOT/wt_table3/$B/exe_HW_sim $S/sim3; cp $WT_ROOT/wt_table4/$B/exe_HW_sim $S/sim4
one () { # clang tag table src opt defs name
  local d=$S/$2/$7; mkdir -p $d; ( cd $WT_ROOT/wt_table$3/sdk; PICCOLO_CLANG=$1 ./piccolo-clang $5 $6 -DWIN_IMG=16 -DWIN_K=3 -DWIN_P=8 examples/$4.c -o $d/p.elf ) > $d/cc.txt 2>&1 || { echo "compile fail" > $d/o.txt; return; }
  ( cd $d; $PICCOLO_ELF_TO_HEX p.elf Mem.hex; timeout 900 $S/sim$3 +v0 +tohost ) > $d/o.txt 2>&1; rm -f $d/Mem.hex; }
scan () { C=$1; V=$2
  for m in C_PREP C_SW C2_DSTART; do one $C $V 3 window_poc_roofline -O2 -DMODE_$m $m; done
  one $C $V 4 window_poc_vec_kernels -O3 -DX_ veck
  g () { grep -hoE "ROOF: .*cycles=[0-9]+" $S/$V/$1/o.txt | grep -oE "[0-9]+$"; }; k () { grep -hoE "KERN median impl $1 cyc=[0-9]+ instret=[0-9]+" $S/$V/veck/o.txt | sed 's/.*cyc=//;s/instret=//'; }
  echo "$V C_PREP=$(g C_PREP) C_sw=$(g C_SW) C2=$(g C2_DSTART) median_naive=$(k naive) vecfu=$(k vecfu_mem) drain=$(k wb_vec_drain) e2e=$(k wb_vec_e2e)"; }
echo "WANTED C_PREP=1204 C_sw=8336 C2=470 median_naive=16153 14644 vecfu=8842 drain=1916 e2e=2788"
P=/tool/pandora64/.package; n=0
for p in llvm-14.0.6-gcc1120 llvm-15.0.0-gcc1210 llvm-16.0.5-gcc1210 llvm-18.1.8 llvm-19.1.3 llvm-19.1.7-gcc1020 llvm-20.1.7-gcc1020 llvm-21.1.0-gcc1520 llvm-22.1.8 llvm-23.1.0; do
  [ -x $P/$p/bin/clang ] || { echo "$p: no clang"; continue; }
  ( export PATH=$P/$p/bin:$PATH; scan $P/$p/bin/clang $p ) & n=$((n+1)); [ $((n%5)) = 0 ] && wait
done; wait; echo SCAN_DONE
