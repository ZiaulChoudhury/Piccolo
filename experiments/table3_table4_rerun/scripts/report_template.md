# Table 3 and Table 4 on the fixed-schedule RTL

## Summary

- **The fix barely changes either table.** Table 3: the fix alone changes `T_4` by at most 13 cycles and one `S_4` cell, 3.73× to 3.74×. Table 4: {{CELLS4}} of 24 cells change in the second decimal, the largest from 8.47× to 8.55×. The end-to-end range quoted in the introduction and conclusion becomes **1.59×–3.26×** (was 1.59×–3.24×).
- **Reason:** inside the SoC, the data cache delivers one strip only about every 12 cycles at P=8. The unfixed buffer needs 4 cycles per strip, so it already kept up. See "Why so little changes".
- **All checks pass:** {{CHECKS}} acceptance checks over 42 Table 3 runs and 4 Table 4 runs, after both unfixed gates reproduced the old numbers with zero difference.
- **At P=16, `S_4` changes too (6.54× to 6.59×, and 6.76× to 6.74×), but not because of the fix.** Unfixed RTL gives the same new values with the corrected test program. See "Effect of the fix alone".
- **A second fault was found and fixed on the `main` branch:** the wrapper read one beat past the end of the input. See "Anomalies".

`T_4` and `S_4` contain the modeled term `drain_n / P`, as in the paper. Everything else is measured in simulation.

## Table 3 (Section 6.6)

{{T3}}

**Old and new, and what limits each overlapped pair:**

{{T3C}}

`C_sw` variation across P: 16×16 {{VAR16}}% (old 1.4%), 128×128 {{VAR128}}% (old 2.2%).

### Effect of the fix alone

The same program files were also run on the same tree with only the `pw_active` change undone. Packing and drain times are identical in every frame.

{{CONTROL}}

The control reproduces the paper's P=4 and P=8 values exactly, at both sizes. For P=16 it gives the new values, not the paper's. The likely reason is the test program: the original P=16 sweep used an uncommitted version that ignored Gate 5 and skipped the check after it, and `FU_instr` differs from the paper on unfixed RTL too. That version no longer exists, so this could not be confirmed directly.

### Isolated runs and measured wall time

Busy cycles are from `C2_DSTART`.

{{ISO}}

### Per frame

{{FR}}

### Single-frame run for Section 7.2 (128×128, K=3, P=8, cold D$)

{{SINGLE}}

The change from the paper's 19,547 and 400,651 comes from the start mode, not from the fix. `C_sw / C2_dstart` is {{CSWC2}}.

## Table 4 (Section 7.2), 128×128, K=3, P=8

New / old. The two supplementary columns are for reference and do not replace the `-O3` baseline.

{{T4}}

All software timings (`naive`, `opt`, `vecfu_mem`, `pack`) equal the unfixed runs exactly wherever an old value exists. The window-buffer timings improve by at most {{MAXWB}}%.

**16×16:**

{{T416}}

### Section 7.2 text

{{PROSE}}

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
{{GATE}}
```

**Standalone check of the fix (Section 4.5), on the `main` branch and on the Table 4 branch:**

```
fixed     T_total=2074 II_min=1 II_max=1 wins=15876 line_busy=2070 line_idle=4 merge_busy=2054 merge_idle=20 T_tail=26  mismatches=0 PASS
baseline  T_total=8204 II_min=4 II_max=4 wins=15876 line_busy=6016 line_idle=2188 merge_busy=8192 merge_idle=12 T_tail=473  mismatches=0 PASS
```

**Acceptance checks:** {{CHECKS}}, listed one by one in `acceptance_checks.txt`.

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
| `rerun/table3-pingpong-fixed` | `26b8400` | {{C3}} |
| `rerun/table4-vecfu-fixed` | `ccf7e92` | {{C4}} |
| `rerun/main-soc-pw-fix` | `321ca0e` | {{CM}} |

The patches are in `patches/`.

```
{{TOOLS}}
```

| File | Content |
|---|---|
| `table3_raw_per_frame.csv`, `table3_summary.csv` | Experiment 1 |
| `table4_vec_raw.csv`, `table4_vec_stat.csv`, `table4_summary.csv`, `table4_scalar_drain_genk.csv` | Experiment 2 |
| `logs/table3/`, `logs/table4/` | Raw logs of the measured runs |
| `logs/gate/`, `logs/gate9/`, `logs/control_unfixed/` | Unfixed gates, Gate 9, unfixed control |
| `scripts/` | Run scripts, parser and report generator |
