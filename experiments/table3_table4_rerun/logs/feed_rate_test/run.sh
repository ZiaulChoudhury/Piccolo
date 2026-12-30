source /wrk/xhdhdnobkup4/ziaulc/piccolo_tools/env_rerun.sh; cd /tmp/thr; cp window_poc/TbLineMerge.bsv /tmp/thr/orig.bsv
printf "%-8s %5s | %-28s | %-28s\n" image feed "unfixed line/merge/total" "fixed line/merge/total"
for w in 16 128; do for n in 1 4 6 8 12 13 14; do sed "s/FEED - 1/$n - 1/" orig.bsv > window_poc/TbLineMerge.bsv; window_poc/run_tb_line_merge.sh $w $w 3 8 > o.txt 2>&1
  g(){ f=window_poc/tb_line_merge_ii/single/logs/$1_${w}x${w}_k3_p8.txt; echo "$(grep -oE 'line_busy=[0-9]+' $f | cut -d= -f2) / $(grep -oE 'merge_busy=[0-9]+' $f | cut -d= -f2) / $(grep -oE 'T_total=[0-9]+' $f | cut -d= -f2) $(grep -oE 'REF_CHECK.*(PASS|FAIL)' $f | grep -oE '(PASS|FAIL)$')"; }
  printf "%-8s %5s | %-28s | %-28s\n" ${w}x$w $n "$(g baseline)" "$(g fixed)"; done; done
