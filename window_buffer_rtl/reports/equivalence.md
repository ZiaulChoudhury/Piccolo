# Equivalence Results

Comparison between the cleaned core and the original `--tb fixed` design.

## Window Correctness

All windows match the golden model (same asymmetric 8-bit pixel pattern and same window layout: rightmost column top-to-bottom at the lowest bits, columns right-to-left).

| W×H | K | P | Original wins | Cleaned wins | Match |
|------|---|---|--------------|-------------|-------|
| 16×16 | 3 | 8 | 196 | 196 | ✓ |
| 32×32 | 3 | 8 | 900 | 900 | ✓ |
| 16×16 | 5 | 8 | 144 | 144 | ✓ |
| 32×32 | 5 | 8 | 784 | 784 | ✓ |
| 16×16 | 3 | 2 | 196 | 196 | ✓ |
| 16×16 | 5 | 4 | 144 | 144 | ✓ |

## Cycle Comparison (16×16, K=3, P=8)

| Metric | Original (fixed) | Cleaned | Notes |
|--------|-----------------|---------|-------|
| T_total | 58 | 52 | 6 fewer cycles |
| T_active | 28 | 28 | Same |
| T_warmup | 17 | 6 | 11 fewer: removed 10-stage barrel shifter pipeline |
| II_min | 1 | 1 | Same |
| II_max | 1 | 6 | Band transition gap increased |
| Efficiency | 48.28% | 53.85% | Better due to reduced warmup |

## Cycle Comparison (16×16, K=5, P=8)

| Metric | Original (fixed) | Cleaned | Notes |
|--------|-----------------|---------|-------|
| T_total | 58 | 52 | Same improvement |
| T_active | 24 | 24 | Same |
| T_warmup | 19 | 8 | 11 fewer |
| II_min | 1 | 1 | Same |
| II_max | 1 | 10 | Band transition gap |

## Differences from Original

The cleaned core is faster overall (lower T_total) but has a wider band-transition gap (II_max > 1). The original's barrel shifter pipeline masked the band transition by keeping strips in-flight for 10 stages, which created a natural delay between bands. The cleaned core uses combinational wiring for shifts, eliminating the warmup latency but exposing the BRAM read-combine-write 2-cycle pipeline at band boundaries.

**Steady-state throughput**: 1 beat/cycle in both designs when no stalls. ✓

## Notes
- Original results from `window_poc/tb_line_merge_ii/results.csv` (fixed design rows).
- These comparisons use the same golden model and pixel pattern as the original `tb_line_merge_suite.py`.
