#!/bin/bash
# Run functional tests for the cleaned window-buffer core.
# Usage: ./tb/run_tests.sh

set -e
cd "$(dirname "$0")/.."

PYTHON=python3.11
PASS=0
FAIL=0
SKIP=0

run_test() {
    local K=$1 P=$2 W=$3 H=$4 IC=${5:-1024}
    local TAG="${K}_${P}"
    local WINBITS=$((K*K*8))
    
    rm -rf "build/${TAG}"
    
    # Generate and build
    if ! make sim K=$K P=$P W=$W H=$H IC=$IC 2>&1 | tail -1 | grep -q "rtl_ok=1"; then
        echo "FAIL $TAG ${W}x${H}: build or sim error"
        FAIL=$((FAIL+1))
        return
    fi
    
    # Golden check
    if $PYTHON tb/golden.py "build/${TAG}/dump.txt" $W $H $K $P --pmax $P --winbits $WINBITS 2>&1 | grep -q "PASS"; then
        echo "PASS $TAG ${W}x${H}"
        PASS=$((PASS+1))
    else
        echo "FAIL $TAG ${W}x${H}: golden mismatch"
        FAIL=$((FAIL+1))
    fi
}

echo "=== Equivalence with original fixed design (small cases) ==="
run_test 3 8 16 16
run_test 3 8 32 32
run_test 5 8 16 16
run_test 5 8 32 32

echo ""
echo "=== P < K cases (supported by original: K=3,P=2 and K=5,P=4) ==="
run_test 3 2 16 16
run_test 5 4 16 16

echo ""
echo "=== Extended P < K cases (new support) ==="
run_test 3 1 16 16
run_test 5 1 16 16
run_test 5 2 16 16
run_test 7 1 16 16
run_test 7 2 16 16
run_test 7 4 16 16
run_test 9 1 16 16
run_test 9 2 16 16
run_test 9 4 16 16
run_test 9 8 16 16

echo ""
echo "=== P >= K cases for K=7,9 ==="
run_test 7 8 16 16
run_test 9 16 16 16

echo ""
echo "=== Light matrix (IC=32, various heights) ==="
for K in 3 5 7 9; do
    for P in 1 2 4 8 16; do
        H=$((3 * (K + P)))
        run_test $K $P 32 $H 32
    done
done

echo ""
echo "=== Full depth IC=1024 ==="
run_test 3 4 1024 8 1024

echo ""
echo "===================="
echo "PASS: $PASS  FAIL: $FAIL  SKIP: $SKIP"
echo "===================="
