# Table 3 and Table 4 on the fixed-schedule RTL

## Summary

- **The fix barely changes either table.** Table 3: the fix alone changes `T_4` by at most 13 cycles and one `S_4` cell, 3.73× to 3.74×. Table 4: 14 of 24 cells change in the second decimal, the largest from 8.47× to 8.55×. The end-to-end range quoted in the introduction and conclusion becomes **1.59×–3.26×** (was 1.59×–3.24×).
- **Reason:** inside the SoC, the data cache delivers one strip only about every 12 cycles at P=8. The unfixed buffer needs 4 cycles per strip, so it already kept up. See "Why so little changes".
- **All checks pass:** 222 of 222 acceptance checks over 42 Table 3 runs and 4 Table 4 runs, after both unfixed gates reproduced the old numbers with zero difference.
- **At P=16, `S_4` changes too (6.54× to 6.59×, and 6.76× to 6.74×), but not because of the fix.** Unfixed RTL gives the same new values with the corrected test program. See "Effect of the fix alone".
- **A second fault was found and fixed on the `main` branch:** the wrapper read one beat past the end of the input. See "Anomalies".

`T_4` and `S_4` contain the modeled term `drain_n / P`, as in the paper. Everything else is measured in simulation.

## Table 3 (Section 6.6)

| P | 16×16 T_4 | 16×16 C_sw | 16×16 S_4 | 128×128 T_4 | 128×128 C_sw | 128×128 S_4 |
|---:|---:|---:|---:|---:|---:|---:|
| 4 | 9,054 | 8,456 | 3.74× | 707,923 | 654,292 | 3.70× |
| 8 | 5,648 | 8,336 | 5.90× | 420,200 | 644,241 | 6.13× |
| 16 | 5,073 | 8,360 | 6.59× | 379,918 | 640,089 | 6.74× |

**Old and new, and what limits each overlapped pair:**

| IMG | P | T_4 old | T_4 new (unrounded) | Change | S_4 old | S_4 new | Pairs 1/2/3 limited by |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 16 | 4 | 9,066.25 | 9,054.25 | -0.13% | 3.73× | 3.74× | work / work / work |
| 16 | 8 | 5,650.5 | 5,647.5 | -0.05% | 5.90× | 5.90× | pack / work / pack |
| 16 | 16 | 5,115.75 | 5,072.75 | -0.84% | 6.54× | 6.59× | pack / pack / pack |
| 128 | 4 | 707,936 | 707,923 | -0.00% | 3.70× | 3.70× | work / work / work |
| 128 | 8 | 420,200 | 420,200 | +0.00% | 6.13× | 6.13× | pack / pack / pack |
| 128 | 16 | 378,759 | 379,918 | +0.31% | 6.76× | 6.74× | pack / pack / pack |

`C_sw` variation across P: 16×16 1.4% (old 1.4%), 128×128 2.2% (old 2.2%).

### Effect of the fix alone

The same program files were also run on the same tree with only the `pw_active` change undone. Packing and drain times are identical in every frame.

| IMG | P | T_4 in the paper | T_4 unfixed (control) | T_4 fixed | Fixed minus control | S_4 control | S_4 fixed |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 16 | 4 | 9,066.25 | 9,066.25 | 9,054.25 | -12 | 3.73× | 3.74× |
| 16 | 8 | 5,650.5 | 5,650.5 | 5,647.5 | -3 | 5.90× | 5.90× |
| 16 | 16 | 5,115.75 | 5,076.75 | 5,072.75 | -4 | 6.59× | 6.59× |
| 128 | 4 | 707,936 | 707,936 | 707,923 | -13 | 3.70× | 3.70× |
| 128 | 8 | 420,200 | 420,200 | 420,200 | +0 | 6.13× | 6.13× |
| 128 | 16 | 378,759 | 379,918 | 379,918 | +0 | 6.74× | 6.74× |

The control reproduces the paper's P=4 and P=8 values exactly, at both sizes. For P=16 it gives the new values, not the paper's. The likely reason is the test program: the original P=16 sweep used an uncommitted version that ignored Gate 5 and skipped the check after it, and `FU_instr` differs from the paper on unfixed RTL too. That version no longer exists, so this could not be confirmed directly.

### Isolated runs and measured wall time

Busy cycles are from `C2_DSTART`.

| IMG | P | C2_dstart old → new | C2_dstart_drain old → new | T_4_meas old → new | S_meas | O_4 new | mkLine busy | mkMerge busy |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 16 | 4 | 814 → 814 | 5,989 → 5,989 | 25,666 → 25,675 | 1.32× | 5,081 | 176 | 242 |
| 16 | 8 | 470 → 470 | 5,643 → 5,643 | 24,848 → 24,847 | 1.34× | 3,241.5 | 80 | 121 |
| 16 | 16 | 456 → 456 | 5,631 → 5,631 | 24,597 → 24,593 | 1.36× | 2,281.75 | 32 | 64 |
| 128 | 4 | 44,126 → 44,111 | 443,144 → 443,133 | 1,944,773 → 1,944,756 | 1.35× | 393,506 | 11,152 | 15,360 |
| 128 | 8 | 23,652 → 23,652 | 436,508 → 436,507 | 1,885,081 → 1,885,081 | 1.37× | 254,972.875 | 6,016 | 7,679 |
| 128 | 16 | 23,504 → 23,504 | 436,395 → 436,395 | 1,866,091 → 1,866,091 | 1.37× | 186,278.4375 | 2,944 | 4,096 |

### Per frame

| IMG | P | Frame | Pack | FU_instr | drain | F_n |
|---:|---:|---:|---:|---:|---:|---:|
| 16 | 4 | 1 | 1,720 | 971 | 4,571 | 2,113.75 |
| 16 | 4 | 2 | 1,970 | 1,043 | 4,525 | 2,174.25 |
| 16 | 4 | 3 | 1,837 | 421 | 4,525 | 1,552.25 |
| 16 | 4 | 4 | 1,274 | 395 | 4,396 | 1,494 |
| 16 | 8 | 1 | 1,399 | 585 | 4,764 | 1,180.5 |
| 16 | 8 | 2 | 1,237 | 553 | 4,768 | 1,149 |
| 16 | 8 | 3 | 1,145 | 326 | 4,720 | 916 |
| 16 | 8 | 4 | 931 | 280 | 5,212 | 931.5 |
| 16 | 16 | 1 | 1,320 | 511 | 4,764 | 808.75 |
| 16 | 16 | 2 | 1,199 | 573 | 4,768 | 871 |
| 16 | 16 | 3 | 1,089 | 307 | 4,720 | 602 |
| 16 | 16 | 4 | 864 | 275 | 5,212 | 600.75 |
| 128 | 4 | 1 | 93,452 | 72,510 | 349,335 | 159,843.75 |
| 128 | 4 | 2 | 131,231 | 72,256 | 349,289 | 159,578.25 |
| 128 | 4 | 3 | 131,140 | 72,256 | 349,289 | 159,578.25 |
| 128 | 4 | 4 | 131,135 | 44,161 | 365,239 | 135,470.75 |
| 128 | 8 | 1 | 76,329 | 37,512 | 381,139 | 85,154.375 |
| 128 | 8 | 2 | 92,044 | 37,273 | 381,090 | 84,909.25 |
| 128 | 8 | 3 | 92,004 | 37,273 | 381,090 | 84,909.25 |
| 128 | 8 | 4 | 92,000 | 22,165 | 365,264 | 67,823 |
| 128 | 16 | 1 | 69,452 | 38,227 | 381,139 | 62,048.1875 |
| 128 | 16 | 2 | 88,110 | 38,297 | 381,090 | 62,115.125 |
| 128 | 16 | 3 | 87,979 | 38,297 | 381,090 | 62,115.125 |
| 128 | 16 | 4 | 87,975 | 23,573 | 365,264 | 46,402 |

### Single-frame run for Section 7.2 (128×128, K=3, P=8, cold D$)

| Version | C2_dstart | C2_dstart_drain | Scalar drain share |
|---|---:|---:|---:|
| Blocking `win.start`, unfixed (in paper now) | 19,547 | 400,651 | 95.1% |
| Non-blocking `win.start`, unfixed (`26b8400`) | 23,652 | 436,508 | 94.6% |
| Non-blocking `win.start`, fixed | 23,652 | 436,507 | 94.6% |

The change from the paper's 19,547 and 400,651 comes from the start mode, not from the fix. `C_sw / C2_dstart` is 27.2.

## Table 4 (Section 7.2), 128×128, K=3, P=8

New / old. The two supplementary columns are for reference and do not replace the `-O3` baseline.

| Kernel | Mem-Fed vs Scalar `-O3` | WB+VecFU vs Scalar `-O3` | Drain-Only vs Mem-Fed | End-to-End vs Mem-Fed | [Supp.] Mem-Fed vs SW-Opt | [Supp.] WB+VecFU vs SW-Opt |
|---|---:|---:|---:|---:|---:|---:|
| 3×3 Median | 1.74× / 1.74× | 8.55× / 8.47× | 4.91× / 4.87× | 3.26× / 3.24× | 1.75× | 8.61× |
| Census / LBP | 0.98× / 0.98× | 4.83× / 4.78× | 4.91× / 4.87× | 3.26× / 3.24× | 0.98× | 4.82× |
| Erosion | 0.97× / 0.97× | 4.71× / 4.68× | 4.85× / 4.82× | 3.21× / 3.19× | 0.95× | 4.59× |
| Gaussian | 0.54× / 0.54× | 2.50× / 2.46× | 4.65× / 4.58× | 3.17× / 3.13× | 0.54× | 2.49× |
| Sobel | 0.60× / 0.60× | 1.77× / 1.77× | 2.98× / 2.96× | 2.40× / 2.39× | 0.65× | 1.93× |
| Canny NMS | 0.83× / 0.83× | 1.45× / 1.45× | 1.75× / 1.75× | 1.59× / 1.59× | 0.83× | 1.45× |

All software timings (`naive`, `opt`, `vecfu_mem`, `pack`) equal the unfixed runs exactly wherever an old value exists. The window-buffer timings improve by at most 1.7%.

**16×16:**

| Kernel | Mem-Fed vs Scalar `-O3` | WB+VecFU vs Scalar `-O3` | Drain-Only vs Mem-Fed | End-to-End vs Mem-Fed | [Supp.] Mem-Fed vs SW-Opt | [Supp.] WB+VecFU vs SW-Opt |
|---|---:|---:|---:|---:|---:|---:|
| 3×3 Median | 1.83× / 1.83× | 8.43× / 8.43× | 4.61× / 4.61× | 3.17× / 3.17× | 1.86× | 8.57× |
| Census / LBP | 1.00× / 1.00× | 4.76× / 4.76× | 4.77× / 4.77× | 3.23× / 3.23× | 0.99× | 4.74× |
| Erosion | 1.03× / 1.03× | 4.81× / 4.81× | 4.67× / 4.67× | 3.18× / 3.18× | 0.98× | 4.60× |
| Gaussian | 0.55× / 0.55× | 2.37× / 2.37× | 4.33× / 4.33× | 3.03× / 3.03× | 0.56× | 2.41× |
| Sobel | 0.65× / 0.65× | 1.73× / 1.73× | 2.66× / 2.66× | 2.12× / 2.12× | 0.69× | 1.82× |
| Canny NMS | 0.85× / 0.85× | 1.43× / 1.43× | 1.68× / 1.68× | 1.61× / 1.61× | 0.84× | 1.41× |

### Section 7.2 text

| Metric | Old (unfixed RTL) | New (fixed RTL) |
|---|---:|---:|
| 16×16 Drain-Only vs Mem-Fed | 1.68×–4.77× | 1.68×–4.77× |
| 16×16 End-to-End vs Mem-Fed | 1.61×–3.23× | 1.61×–3.23× |
| 128×128 scalar drain (`gen_kernels`) vs SW-Naive | 0.58×–0.79× | 0.58×–0.79× |
| 16×16 scalar drain (`gen_kernels`) vs SW-Naive | 0.57×–0.80× | 0.57×–0.80× |
| 128×128 Drain-Only vs Mem-Fed | 1.75×–4.87× | 1.75×–4.91× |
| 128×128 End-to-End vs Mem-Fed (also introduction and conclusion) | 1.59×–3.24× | 1.59×–3.26× |
| 128×128 kernels where Mem-Fed loses to scalar | 5 of 6 | 5 of 6 |
| 128×128 Mem-Fed cyc/win, Median/Census/Erosion/Gaussian | 42.98–44.96 | 42.98–44.96 |
| 128×128 Mem-Fed cyc/win, Canny | 77.75 | 77.75 |
| 128×128 scalar cyc/win, Gaussian | 24.16 | 24.16 |
| 128×128 scalar cyc/win, Median | 76.43 | 76.43 |
| 128×128 WB+VecFU drain cyc/win, 4 fastest | 8.92–9.82 | 8.86–9.66 |
| 128×128 WB+VecFU drain cyc/win, Sobel | 19.00 | 18.93 |
| 128×128 WB+VecFU drain cyc/win, Canny | 44.36 | 44.36 |
| 128×128 WB+VecFU `lbusy` | 6,016 | 4,084–4,106 |
| 128×128 WB+VecFU `mbusy` | 8,192 | 2,105–2,122 |
| 128×128 WB+VecFU `lfull` (backpressured cycles) | 127,463–651,441 | 127,354–651,328 |
| 128×128 packing cycles, and share of end-to-end on the 4 fastest | ~72k, ~33% | 72,075–72,144, 32.0–33.9% |

## Why so little changes

The standalone testbench offers a strip in every cycle. There the fix matters: 8,204 cycles become 2,074. In the SoC the strips come from the data cache, which handles one request at a time. At 128×128, P=8, `C2_dstart` is 23,652 cycles for 2,048 strips.

To test this, the standalone testbench was changed to offer one strip every N cycles (128×128, K=3, P=8; `logs/feed_rate_test/`):

| One strip every | Unfixed: line busy / merge busy / total | Fixed: line busy / merge busy / total |
|---:|---:|---:|
| 1 cycle | 6,016 / 8,192 / 8,204 | 2,070 / 2,054 / 2,074 |
| 4 cycles | 6,016 / 8,192 / 8,215 | 6,016 / 8,192 / 8,215 |
| 12 cycles | 6,016 / 8,192 / 24,591 | 6,016 / 8,192 / 24,591 |

At 4 cycles per strip or slower, both versions behave the same. The fix only helps when strips have queued up behind a stalled buffer, which happens in the 128×128 runs of Table 4 while the vector unit drains.

For the same reason, `mkLine` busy can still read 80 or 6,016 with the fix. Stop condition 5 of the brief takes that as a sign of an unfixed build. The run was paused there; the owner decided to continue and to report the counters as measured. The generated Verilog was checked and contains the separate wires.

## Proof that the setup is right

**Unfixed gates (Section 5.2):**

```
Table 3 gate, 26b8400, 16x16 K=3 P=8
ok   C_PREP: [1204, 'PASS']
ok   C2_dstart, mkLine busy, mkMerge busy: [470, 'PASS', 80, 128]
ok   C_sw: [8336, 'PASS']
ok   C4 P: [1399, 1237, 1145, 931]
ok   C4 drain: [4764, 4768, 4720, 5212]
ok   C4_INSTR FU: [585, 553, 323, 283]
ok   T_4_meas: 24848
ok   C4_INSTR gates: G1=PASS G2=PASS(WIN_START_STALL) G3=PASS G4=PASS G5=PASS
ok   T_4: 5650.5
ok   S_4: 5.90
Table 4 gate, ccf7e92, 16x16 K=3 P=8
ok   median: [16153, 8842, 1916, 2788]
ok   median lbusy, mbusy, win_count: [80, 128, 196]
ok   kernels GOLDEN PASS, verify PASS: [6, 6]
ok   all Section 10c 16x16 rows with equal cycles and instret: 24
GATE PASS: 14 of 14 checks
```

**Standalone check of the fix (Section 4.5), on the `main` branch and on the Table 4 branch:**

```
fixed     T_total=2074 II_min=1 II_max=1 wins=15876 line_busy=2070 line_idle=4 merge_busy=2054 merge_idle=20 T_tail=26  mismatches=0 PASS
baseline  T_total=8204 II_min=4 II_max=4 wins=15876 line_busy=6016 line_idle=2188 merge_busy=8192 merge_idle=12 T_tail=473  mismatches=0 PASS
```

**Acceptance checks:** 222 of 222, listed one by one in `acceptance_checks.txt`.

## Anomalies and departures from the brief

1. **Compiler.** The gate failed at first with clang 20.1.7 (`C_sw` 10,555 instead of 8,336). Nine other versions from 14 to 23 were run on the same simulators. Only 21.1.0 and 21.1.8 give the old numbers. Everything here uses 21.1.8. See `logs/clang_scan/`.
2. **Repository.** The worktrees belong to the existing local repository instead of a fresh clone, as the owner asked. The three branches were pushed afterwards, on request; `main` was not touched.
3. **Gate 9 failure on `main` (`XOR_FAIL`, 128×128 scalar).** With the fix, the beat checksum was wrong although all 15,876 windows were correct. Cause: `rg_dma_req` lags `rg_fetch_idx` by one cycle, so one beat past the end is requested; if the buffer is stalled at that moment, the beat is counted. The same program passes without the fix, where the timing hides it. With the owner's approval, a one-line guard was added to `WindowBuffer.bsv` in its own commit, and all four Gate 9 cases pass. See `logs/diag_xor/`.
4. **The same request logic is in both experiment branches**, which were left as the brief specifies. In Table 3 the checksum matches in all 24 instrumented frames. The Table 4 programs do not check it, but they compare every output pixel.
5. **Gate 9 expectations** are exact, but with the fix the busy counts depend on when the CPU drains. Another compiler can change the scalar values slightly. The full `drain_modes_validate.sh` was not run.
6. **Patch 1** lost its tabs in the brief and was applied with `--ignore-whitespace`. The code is the same as on `main`.
7. **16×16, P=8 snapshot for Table 3.** The old one was written by hand. Apart from the fix, the generated one differs in comments, unused registers and names, and in a deeper `winQ` (2,048 instead of 32). A frame has only 28 beats, so neither can fill.
8. **128×128, P=8 and P=16 of Table 3** ran in separate copies of the same commit, in parallel, to save time. The build log for P=8 was overwritten by accident and made again; the rebuilt Verilog is identical and `C2_DSTART` repeats exactly.
9. **An earlier attempt** was stopped at stop condition 5. Its logs are in `logs/halted_first_attempt/` and are not used.

## Branches, tools and files

The CSVs, logs and this report are on `rerun/main-soc-pw-fix`, in `experiments/table3_table4_rerun/`. The commits below are the code changes and the experiment log.

| Branch | Base | Commits |
|---|---|---|
| `rerun/table3-pingpong-fixed` | `26b8400` | `de56caa` Table 3 rerun: pw_active fix, P=16 shift, Gate 5 strip count, stress polling |
| `rerun/table4-vecfu-fixed` | `ccf7e92` | `69e6f10` Enable fixed schedule for Table 4 snapshots<br>`da770d3` Cherry-pick f026e85: pw_active fix in gen_lb_snapshot.py |
| `rerun/main-soc-pw-fix` | `321ca0e` | `f672617` Record the Table 3 and Table 4 reruns with the fixed schedule<br>`0371536` Apply the pw_active fix to SoC snapshots by default<br>`924e877` WindowBuffer: do not request a beat past the end of the stream |

The patches are in `patches/`.

```
bsc: Bluespec Compiler, version 2026.01-49-g02eab086 (build 02eab086)
Verilator 5.020 2024-01-01 rev UNKNOWN.REV
clang version 21.1.8 (https://github.com/conda-forge/clangdev-feedstock 4bdd452b1191c8d699081e2f0b2c168c5a97407b)
LLD 21.1.8 (https://github.com/conda-forge/llvmdev-feedstock 8fd8b0e42878a6b0dcc2daa64630b09bbc1ca1a4) (compatible with GNU linkers)
Python 3.11.7
g++ (GCC) 8.5.0 20210514 (Red Hat 8.5.0-28)
GNU Make 4.2.1
git version 2.43.7
Linux 4.18.0-553.125.1.el8_10.x86_64
```

| File | Content |
|---|---|
| `table3_raw_per_frame.csv`, `table3_summary.csv` | Experiment 1 |
| `table4_vec_raw.csv`, `table4_vec_stat.csv`, `table4_summary.csv`, `table4_scalar_drain_genk.csv` | Experiment 2 |
| `logs/table3/`, `logs/table4/` | Raw logs of the measured runs |
| `logs/gate/`, `logs/gate9/`, `logs/control_unfixed/` | Unfixed gates, Gate 9, unfixed control |
| `scripts/` | Run scripts, parser and report generator |
