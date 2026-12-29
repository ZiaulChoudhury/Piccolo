# PR: Extract cleaned standalone window-buffer core

## Branch and Base

- **Branch**: `window-buffer-rtl-clean` from `tb-pipeline-ii` @ `f026e85`
- **Base**: `tb-pipeline-ii`

## Folder Layout

All new files under `window_buffer_rtl/`. No modifications to `window_poc/`, the Piccolo core, or any existing code.

```
window_buffer_rtl/
  README.md, Makefile
  gen/gen_core.py          # Generator for one (K,P,IC,D) configuration
  tb/TbCore.bsv            # Self-checking Bluesim testbench
  tb/golden.py             # Python golden model
  tb/run_tests.sh          # Full regression runner
  reports/build_checks.md  # Build pass/fail table
  reports/equivalence.md   # Comparison with original
  generated/3_8/           # Committed example
  generated/9_64/          # Committed example
```

## Inventory of the Original (K=3, P=8)

| Structure | Location | Data bits |
|-----------|----------|-----------|
| mem (BRAM FIFO) | mkLine | 262,144 (8192×32) |
| inQ (32-deep) | mkLine | 2,560 |
| shorOut0 (64-deep) | mkLine | 5,120 |
| shift_left (10 stages) | mkLine | 880 |
| shift_right (10 stages) | mkLine | 880 |
| shift_right2 (10 stages) | mkLine | 880 |
| barrel_shift (10 stages) | mkMerge | 880 |
| q0, q1, qK pipelines | mkMerge | 352 |
| winQ (16-deep) | mkMerge | 32,768 |
| coax[8] | mkMerge | 2,048 |
| Perf + flow counters | both | 480 |
| **Total** | | **~306 kbits** |

## Storage After Cleanup (K=3, P=8)

| Structure | Bits | Reason |
|-----------|------|--------|
| Overlap BRAM | 16,384 (1024×16) | Exactly (K-1)×D × IC_MAX |
| inQ (depth 1) | 64 | Pipeline skid buffer |
| outQ (depth 2) | ~160 | Decouple BRAM read latency |
| coax[8] | 576 (8×72) | Exactly P × K² × D |
| Merge pipeline | ~370 | q_in + outQ |
| Drained counters | 32 | 2×16 for in/out tracking |
| **Total** | **~17.4 kbits** | **~17.6× reduction** |

## Changes from the Piccolo RTL

1. Removed 4 barrel shifter pipelines (10 stages each) → combinational wiring
2. Removed deep queues (inQ 32→1, shorOut0 64→2, winQ 16→2)
3. Removed merge pipeline stages (q0, q1, qK → single-cycle)
4. Removed perf counters, pw_active, unused config registers (kernel, mx)
5. Exactly sized overlap BRAM: (K_MAX-1)×D wide × IC_MAX deep
6. Exactly sized window registers: K_MAX²×D per lane
7. Input is exactly P elements (not P+K-1 padded)
8. Runtime K, P, I_c configurability
9. Generalized P < K fill to all F = ceil((K-1)/P) sweeps
10. Per-lane valid mask on output

## Equivalence Results

| Config | Original wins | Cleaned wins | Match |
|--------|-------------|-------------|-------|
| 16×16, K=3, P=8 | 196 | 196 | ✓ |
| 32×32, K=3, P=8 | 900 | 900 | ✓ |
| 16×16, K=5, P=8 | 144 | 144 | ✓ |
| 32×32, K=5, P=8 | 784 | 784 | ✓ |
| 16×16, K=3, P=2 | 196 | 196 | ✓ |
| 16×16, K=5, P=4 | 144 | 144 | ✓ |

Warmup: 17→6 cycles (K=3). Steady-state II: 1 beat/cycle (same as original fixed design).

## Build Results

39/39 functional tests pass. Two committed Verilog examples:

| Config | Build | BRAM Check | Pin Count | Compile |
|--------|-------|------------|-----------|---------|
| K=3, P=8 | PASS | 1024×16 ✓ | 7 ✓ | 2.6s |
| K=9, P=64 | PASS | 1024×64 ✓ | 7 ✓ | 3.0s |

## Missing Checks

- Verilator/Yosys structural checks not available
- Verilog smoke test not run
- Builds for P=512 not yet generated

## No Synthesis Was Run
