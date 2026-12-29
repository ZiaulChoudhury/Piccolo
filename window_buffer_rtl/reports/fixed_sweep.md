# Fixed-mode sweep

**Preliminary, post-synthesis only.** No place and route, no power analysis.

K, P and I_c are constants. K in {3, 5, 7, 9}, P from 2 to 512, I_c = 1024, D = 8.
33 of 36 points finished.

| | |
|---|---|
| Tool | Vivado v.2027.1.0 (lin64) Build 6775324 |
| Part | `xcvu9p-flga2104-2L-e` |
| Clock | 5.000 ns |
| Flow | `synth_design` out of context, `keep_hierarchy` on `mkCore`, `mkLine` and `mkMerge`, no `dont_touch` |
| Design state | Synthesized |

All area values are the `mkCore` row of the hierarchical report. The stimulus and
reduction logic of `mkHardware` are excluded. WNS is for the whole `mkHardware` top and is
an estimate before placement.

## Results

| K | P | LUT | FF | LUTRAM | SRL | RAMB36 | RAMB18 | BRAM36 equiv | WNS ns | Synth s | Status |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 3 | 2 | 23 | 141 | 0 | 0 | 0 | 1 | 0.5 | 3.049 | 110 | PASS |
| 3 | 4 | 41 | 208 | 0 | 0 | 0 | 1 | 0.5 | 3.034 | 106 | PASS |
| 3 | 8 | 58 | 338 | 0 | 0 | 0 | 1 | 0.5 | 3.015 | 101 | PASS |
| 3 | 16 | 96 | 596 | 0 | 0 | 0 | 1 | 0.5 | 2.992 | 87 | PASS |
| 3 | 32 | 180 | 1,110 | 0 | 0 | 0 | 1 | 0.5 | 2.964 | 116 | PASS |
| 3 | 64 | 340 | 2,136 | 0 | 0 | 0 | 1 | 0.5 | 2.924 | 175 | PASS |
| 3 | 128 | 663 | 4,186 | 0 | 0 | 0 | 1 | 0.5 | 2.878 | 182 | PASS |
| 3 | 256 | 1,302 | 8,285 | 0 | 0 | 0 | 1 | 0.5 | 2.845 | 184 | PASS |
| 3 | 512 | 2,569 | 16,481 | 0 | 0 | 0 | 1 | 0.5 | 2.811 | 294 | PASS |
| 5 | 2 | 24 | 286 | 0 | 0 | 1 | 0 | 1.0 | 2.774 | 106 | PASS |
| 5 | 4 | 24 | 383 | 0 | 0 | 1 | 0 | 1.0 | 3.016 | 99 | PASS |
| 5 | 8 | 58 | 578 | 0 | 0 | 1 | 0 | 1.0 | 2.999 | 102 | PASS |
| 5 | 16 | 96 | 964 | 0 | 0 | 1 | 0 | 1.0 | 2.978 | 90 | PASS |
| 5 | 32 | 177 | 1,734 | 0 | 0 | 1 | 0 | 1.0 | 2.952 | 147 | PASS |
| 5 | 64 | 338 | 3,272 | 0 | 0 | 1 | 0 | 1.0 | 2.918 | 282 | PASS |
| 5 | 128 | 662 | 6,346 | 0 | 0 | 1 | 0 | 1.0 | 2.866 | 211 | PASS |
| 5 | 256 | 1,301 | 12,493 | 0 | 0 | 1 | 0 | 1.0 | 2.833 | 311 | PASS |
| 5 | 512 |  |  |  |  |  |  |  |  |  | running |
| 7 | 2 | 24 | 494 | 0 | 0 | 1 | 1 | 1.5 | 2.796 | 106 | PASS |
| 7 | 4 | 72 | 626 | 0 | 0 | 1 | 1 | 1.5 | 2.972 | 102 | PASS |
| 7 | 8 | 59 | 882 | 0 | 0 | 1 | 1 | 1.5 | 2.988 | 94 | PASS |
| 7 | 16 | 97 | 1,396 | 0 | 0 | 1 | 1 | 1.5 | 2.968 | 94 | PASS |
| 7 | 32 | 179 | 2,422 | 0 | 0 | 1 | 1 | 1.5 | 2.943 | 233 | PASS |
| 7 | 64 | 340 | 4,472 | 0 | 0 | 1 | 1 | 1.5 | 2.916 | 287 | PASS |
| 7 | 128 | 654 | 8,570 | 0 | 0 | 1 | 1 | 1.5 | 2.858 | 312 | PASS |
| 7 | 256 | 1,292 | 16,764 | 0 | 0 | 1 | 1 | 1.5 | 2.825 | 686 | PASS |
| 7 | 512 |  |  |  |  |  |  |  |  |  | running |
| 9 | 2 | 25 | 767 | 0 | 0 | 2 | 0 | 2.0 | 3.003 | 109 | PASS |
| 9 | 4 | 23 | 928 | 0 | 0 | 2 | 0 | 2.0 | 2.975 | 103 | PASS |
| 9 | 8 | 25 | 1,249 | 0 | 0 | 2 | 0 | 2.0 | 2.974 | 97 | PASS |
| 9 | 16 | 95 | 1,892 | 0 | 0 | 2 | 0 | 2.0 | 2.955 | 241 | PASS |
| 9 | 32 | 175 | 3,174 | 0 | 0 | 2 | 0 | 2.0 | 2.930 | 270 | PASS |
| 9 | 64 | 338 | 5,736 | 0 | 0 | 2 | 0 | 2.0 | 2.904 | 343 | PASS |
| 9 | 128 | 662 | 10,858 | 0 | 0 | 2 | 0 | 2.0 | 2.852 | 500 | PASS |
| 9 | 256 | 1,299 | 21,100 | 0 | 0 | 2 | 0 | 2.0 | 2.819 | 1453 | PASS |
| 9 | 512 |  |  |  |  |  |  |  |  |  | not run |

Unfinished or failed: `5_512`: running; `7_512`: running; `9_512`: not run.

The same table with all columns is in `reports/synth_results_fixed.csv`.

## Checks

- **Repeatability:** `9_8` against the earlier `9_8_fixed` run: identical.
- **BRAM against P** (BRAM36 equivalent): K=3: 0.5; K=5: 1.0; K=7: 1.5; K=9: 2.0.
- **Latches and combinational loops:** none in any point.
- **Automatic outlier list:** 
  - `3_256`: mkMerge has +1 flip-flops against the merged size plus control
  - `3_512`: mkMerge has +3 flip-flops against the merged size plus control
  - `5_256`: mkMerge has +1 flip-flops against the merged size plus control
  - K=7: LUT drops from 72 at P=4 to 59 at P=8
  - K=9: LUT drops from 25 at P=2 to 23 at P=4

### Window registers

With one K, overlapping windows hold the same pixels, and Vivado merges those
registers from `P*K*K*D` to `K*(P+K-1)*D`. Control is the lane count and the valid bit.

| K | P | P*K*K*D | K*(P+K-1)*D | mkMerge FF | Difference | Control bits | Unexplained |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 3 | 2 | 144 | 96 | 99 | 3 | 3 | 0 |
| 3 | 4 | 288 | 144 | 148 | 4 | 4 | 0 |
| 3 | 8 | 576 | 240 | 245 | 5 | 5 | 0 |
| 3 | 16 | 1,152 | 432 | 438 | 6 | 6 | 0 |
| 3 | 32 | 2,304 | 816 | 823 | 7 | 7 | 0 |
| 3 | 64 | 4,608 | 1,584 | 1,592 | 8 | 8 | 0 |
| 3 | 128 | 9,216 | 3,120 | 3,129 | 9 | 9 | 0 |
| 3 | 256 | 18,432 | 6,192 | 6,203 | 11 | 10 | 1 |
| 3 | 512 | 36,864 | 12,336 | 12,350 | 14 | 11 | 3 |
| 5 | 2 | 400 | 240 | 243 | 3 | 3 | 0 |
| 5 | 4 | 800 | 320 | 324 | 4 | 4 | 0 |
| 5 | 8 | 1,600 | 480 | 485 | 5 | 5 | 0 |
| 5 | 16 | 3,200 | 800 | 806 | 6 | 6 | 0 |
| 5 | 32 | 6,400 | 1,440 | 1,447 | 7 | 7 | 0 |
| 5 | 64 | 12,800 | 2,720 | 2,728 | 8 | 8 | 0 |
| 5 | 128 | 25,600 | 5,280 | 5,289 | 9 | 9 | 0 |
| 5 | 256 | 51,200 | 10,400 | 10,411 | 11 | 10 | 1 |
| 7 | 2 | 784 | 448 | 451 | 3 | 3 | 0 |
| 7 | 4 | 1,568 | 560 | 564 | 4 | 4 | 0 |
| 7 | 8 | 3,136 | 784 | 789 | 5 | 5 | 0 |
| 7 | 16 | 6,272 | 1,232 | 1,238 | 6 | 6 | 0 |
| 7 | 32 | 12,544 | 2,128 | 2,135 | 7 | 7 | 0 |
| 7 | 64 | 25,088 | 3,920 | 3,928 | 8 | 8 | 0 |
| 7 | 128 | 50,176 | 7,504 | 7,513 | 9 | 9 | 0 |
| 7 | 256 | 100,352 | 14,672 | 14,682 | 10 | 10 | 0 |
| 9 | 2 | 1,296 | 720 | 723 | 3 | 3 | 0 |
| 9 | 4 | 2,592 | 864 | 868 | 4 | 4 | 0 |
| 9 | 8 | 5,184 | 1,152 | 1,157 | 5 | 5 | 0 |
| 9 | 16 | 10,368 | 1,728 | 1,734 | 6 | 6 | 0 |
| 9 | 32 | 20,736 | 2,880 | 2,887 | 7 | 7 | 0 |
| 9 | 64 | 41,472 | 5,184 | 5,192 | 8 | 8 | 0 |
| 9 | 128 | 82,944 | 9,792 | 9,801 | 9 | 9 | 0 |
| 9 | 256 | 165,888 | 19,008 | 19,018 | 10 | 10 | 0 |

## Findings

**Flip-flops.** `mkMerge` has exactly `K*(P+K-1)*D` window flip-flops at every finished
point. Its only other registers are the lane count and the valid bit. `mkLine` adds the
strip register, `P*D`, and small counters. In the `3_256` netlist the one extra register
is `lanes_reg[5]_rep`, a copy of one lane-count bit that Vivado made for fan-out. Other
points with one extra flip-flop show the same count and were not opened.

**LUTs do not depend on K once P >= K.** The realignment is then a two-way choice between
the first sweep and later ones for `P*D` bits, whatever K is. The rest is control and the
lane mask.

**LUTs are lowest when P < K and P divides K-1** (`3_2`, `5_2`, `5_4`, `7_2`, `9_2`, `9_4`,
`9_8`). Every sweep that emits has the full overlap, so the realignment is wiring and only
about 25 LUTs of control remain.

**K = 7: 72 LUTs at P = 4, 59 at P = 8.** `7_4` is the only point where the fill ends inside
a strip, so its realignment chooses between 4 and 6 stored rows. That takes two bits of
the row counter, and each multiplexer is a LUT4. At P = 8 the choice is between 0 and 6
rows, one bit decides, and the multiplexers are LUT3. Both have 64 of them, but two LUT3
with a common select fit in one physical LUT and two LUT4 often do not.

**K = 9: 25 LUTs at P = 2, 23 at P = 4.** Neither has realignment multiplexers. The
difference is in the control logic of `mkLine`.

**BRAM does not depend on P.** The memory is `(K-1)*D` by 1024 in every configuration.

## Code changes

None in `src/` or `gen/`, so no earlier result is affected. The changes are the build
target, the tests and `synth/run_synth.py`. One of them fixes a reporting bug: a build
that failed the inventory check could be counted as built by `make all-verilog`. All
earlier builds had printed PASS.

## Interruptions

All jobs were killed together at 19:19 by something outside the flow, with no Vivado
error and no out-of-memory message. The three points in progress were restarted from the
beginning. Finished points were not rerun.

## Tests

Bluesim, `make test`. Fixed-mode tests at I_c = 32 run two back-to-back frames, the
second with random stalls on both sides and a partial last band. The full test plan
(all modes) also passes.

| Test | Frames | Result |
|---|---:|---|
| fixed K=3 P=2 | 2 | PASS |
| fixed K=3 P=4 | 2 | PASS |
| fixed K=3 P=8 | 2 | PASS |
| fixed K=3 P=16 | 2 | PASS |
| fixed K=5 P=2 | 2 | PASS |
| fixed K=5 P=4 | 2 | PASS |
| fixed K=5 P=8 | 2 | PASS |
| fixed K=5 P=16 | 2 | PASS |
| fixed K=7 P=2 | 2 | PASS |
| fixed K=7 P=4 | 2 | PASS |
| fixed K=7 P=8 | 2 | PASS |
| fixed K=7 P=16 | 2 | PASS |
| fixed K=9 P=2 | 2 | PASS |
| fixed K=9 P=4 | 2 | PASS |
| fixed K=9 P=8 | 2 | PASS |
| fixed K=9 P=16 | 2 | PASS |
| fixed K=9 P=1 | 2 | PASS |
| fixed full depth K=3 P=4 W=1024 | 1 | PASS |

`mkHardware` Verilog in xsim, I_c = 16:

```
PASS fixed SMOKE K=9 P=8 first=35 beats=310 x=0 toggles=320,323,301,315 sweep8=64 expected8=64
PASS fixed SMOKE K=3 P=2 first=29 beats=544 x=0 toggles=295,320,0,0 sweep8=112 expected8=112
PASS fixed SMOKE K=7 P=4 first=33 beats=388 x=0 toggles=305,303,287,0 sweep8=80 expected8=80
```

## Builds

Every build passed the inventory, memory size, pin, print and `keep_hierarchy` checks.
Seconds are with five builds in parallel.

| Config | Memory | Seconds | Result |
|---:|---:|---:|---:|
| 3_2 | 16x1024 | 2 | PASS |
| 3_4 | 16x1024 | 2 | PASS |
| 3_8 | 16x1024 | 2 | PASS |
| 3_16 | 16x1024 | 3 | PASS |
| 3_32 | 16x1024 | 4 | PASS |
| 3_64 | 16x1024 | 6 | PASS |
| 3_128 | 16x1024 | 13 | PASS |
| 3_256 | 16x1024 | 27 | PASS |
| 3_512 | 16x1024 | 75 | PASS |
| 5_2 | 32x1024 | 2 | PASS |
| 5_4 | 32x1024 | 3 | PASS |
| 5_8 | 32x1024 | 3 | PASS |
| 5_16 | 32x1024 | 5 | PASS |
| 5_32 | 32x1024 | 8 | PASS |
| 5_64 | 32x1024 | 14 | PASS |
| 5_128 | 32x1024 | 29 | PASS |
| 5_256 | 32x1024 | 78 | PASS |
| 5_512 | 32x1024 | 196 | PASS |
| 7_2 | 48x1024 | 3 | PASS |
| 7_4 | 48x1024 | 3 | PASS |
| 7_8 | 48x1024 | 4 | PASS |
| 7_16 | 48x1024 | 8 | PASS |
| 7_32 | 48x1024 | 13 | PASS |
| 7_64 | 48x1024 | 28 | PASS |
| 7_128 | 48x1024 | 66 | PASS |
| 7_256 | 48x1024 | 179 | PASS |
| 7_512 | 48x1024 | 453 | PASS |
| 9_2 | 64x1024 | 3 | PASS |
| 9_4 | 64x1024 | 4 | PASS |
| 9_8 | 64x1024 | 6 | PASS |
| 9_16 | 64x1024 | 11 | PASS |
| 9_32 | 64x1024 | 22 | PASS |
| 9_64 | 64x1024 | 47 | PASS |
| 9_128 | 64x1024 | 127 | PASS |
| 9_256 | 64x1024 | 314 | PASS |
| 9_512 | 64x1024 | 847 | PASS |
