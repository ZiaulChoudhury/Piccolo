#!/bin/bash
# Synthesize all generated window-buffer configurations with Vivado.
# Produces utilization reports in each generated/<K>_<P>/ folder.

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WB_DIR="$(dirname "$SCRIPT_DIR")"
GEN_DIR="${WB_DIR}/generated"
BSV_RTL="/wrk/xhdhdnobkup4/ziaulc/LineBuffer/paper_code/RTL"
TCL="${SCRIPT_DIR}/run_synth.tcl"

# Source Vivado
source /proj/primebuilds/HEAD_PRIME_daily_latest/installs/lin64/HEAD/Vitis/settings64.sh 2>/dev/null

echo "============================================="
echo "Window-Buffer Synthesis (all configurations)"
echo "Vivado: $(which vivado)"
echo "Part: xcvu9p-flga2104-2L-e"
echo "BSV RTL: ${BSV_RTL}"
echo "============================================="
echo ""

# Results CSV
CSV="${WB_DIR}/reports/synth_results.csv"
echo "K,P,LUTs,FFs,BRAM36,BRAM18,DSP,Status,Time_s" > "$CSV"

for config_dir in ${GEN_DIR}/*/; do
    TAG=$(basename "$config_dir")
    K=${TAG%%_*}
    P=${TAG#*_}
    
    echo -n "Synthesizing ${TAG}... "
    
    LOG="${config_dir}/vivado_synth.log"
    START=$SECONDS
    
    # Run Vivado in batch mode
    vivado -mode batch -source "$TCL" -tclargs "$config_dir" "$BSV_RTL" \
        -log "$LOG" -journal "${config_dir}/vivado_synth.jou" \
        > "${config_dir}/vivado_stdout.log" 2>&1
    RC=$?
    ELAPSED=$(( SECONDS - START ))
    
    if [ $RC -eq 0 ] && [ -f "${config_dir}/utilization.rpt" ]; then
        # Parse the utilization report
        LUTS=$(grep -A 2 "| CLB LUTs" "${config_dir}/utilization.rpt" | grep "| CLB LUTs" | awk -F'|' '{print $3}' | tr -d ' ')
        FFS=$(grep "| CLB Registers" "${config_dir}/utilization.rpt" | head -1 | awk -F'|' '{print $3}' | tr -d ' ')
        BRAM36=$(grep "| Block RAM Tile" "${config_dir}/utilization.rpt" | head -1 | awk -F'|' '{print $3}' | tr -d ' ')
        BRAM18=$(grep "| RAMB18" "${config_dir}/utilization.rpt" | head -1 | awk -F'|' '{print $3}' | tr -d ' ')
        DSP=$(grep "| DSPs" "${config_dir}/utilization.rpt" | head -1 | awk -F'|' '{print $3}' | tr -d ' ')
        
        echo "PASS (${ELAPSED}s) LUT=${LUTS} FF=${FFS} BRAM36=${BRAM36} BRAM18=${BRAM18}"
        echo "${K},${P},${LUTS},${FFS},${BRAM36},${BRAM18},${DSP},PASS,${ELAPSED}" >> "$CSV"
    else
        echo "FAIL (${ELAPSED}s)"
        echo "${K},${P},,,,,,FAIL,${ELAPSED}" >> "$CSV"
        # Show last error from log
        grep -i "error" "${config_dir}/vivado_stdout.log" 2>/dev/null | tail -3
    fi
done

echo ""
echo "============================================="
echo "SYNTHESIS RESULTS"
echo "============================================="
column -t -s',' "$CSV"
echo ""
echo "Full reports in each generated/<K>_<P>/utilization.rpt"
