# Standalone hybrid window-buffer core

Extracted from `window_poc/` on `tb-pipeline-ii` (`f026e85`). Nothing outside
`window_buffer_rtl/` is changed.

```
make verilog K=3 P=8 IC=1024 D=8 [FIXED=1]   one self-contained Verilog folder
make all-verilog JOBS=4                      the 18 configurable-mode configurations
make fixed-verilog JOBS=4                    the 36 fixed-mode configurations
make test                                    functional tests (Bluesim)
make smoke                                   mkHardware in xsim (needs Vivado)
python3.11 synth/run_synth.py [3_8 ...]      Vivado synthesis, mkCore table
python3.11 synth/run_synth.py --fixed [...]  the same for the fixed-mode sweep
python3.11 reports/make_reports.py           rebuild the measured tables
python3.11 reports/make_fixed_report.py      rebuild reports/fixed_sweep.md
```

Needs `bsc` and Python 3.7+ (`PYTHON=` selects the interpreter).

| Path | Contents |
|---|---|
| `src/` | BSV sources, the same for every configuration |
| `gen/gen_core.py` | copies `src/` and writes `params.bsvh` |
| `gen/finish_verilog.py` | `keep_hierarchy`, library modules, `files.f`, manifest, inventory check |
| `gen/check_source.py` | checks the `mkHardware` stimulus and signature mapping |
| `tb/` | testbench, geometry-based checker, test plan, xsim smoke test |
| `synth/` | Vivado script and report parser |
| `reports/` | build, equivalence and PR reports |
| `generated/<K>_<P>[_fixed]/` | configurable-mode builds: BSV, Verilog, reports |
| `generated_fixed/<K>_<P>/` | fixed-mode sweep: manifests and Vivado reports; Verilog only for `3_8` and `9_64` |

## Fixed-mode sweep

This is the sweep for the area comparison: K, P and I_c are constants. K is 3, 5, 7
or 9, P is a power of two from 2 to 512, I_c = 1024 and D = 8. Results are in
`reports/fixed_sweep.md` and `reports/synth_results_fixed.csv`.

```
make test && python3.11 tb/smoke_hw.py --fixed
make fixed-verilog JOBS=5
python3.11 synth/run_synth.py --fixed 3_2 5_2 7_2 9_2 -j 4    some points
python3.11 synth/run_synth.py --fixed -j 1 --timeout 240      all points, minutes per run
python3.11 reports/make_fixed_report.py
```

- Build the Verilog before synthesis. Only two folders have it in the repository.
- A failed build removes its manifest, so it cannot be synthesized, and fails the target.
- The CSV always has 36 rows. A point without a finished run has empty values and the
  reason in `status`.
- Peak memory of one Vivado run: 12 GB for `9_64`, 17 GB for `9_128` and `3_512`, 29 GB
  for `9_256`. Run the P = 512 points one at a time.

## How it works

One datapath handles the first sweep, the fill sweeps and steady state.

1. `put` reads the overlap word of the current column and registers the strip.
2. One cycle later the memory output sits directly below the strip, so
   `{strip, overlap}` is contiguous in rows. The word keeps its newest row in the
   top element, which is why no phase needs a special case.
3. The aggregate is realigned so that the oldest stored row is element 0, and
   shifted into the window registers. The newest `K-1` rows are written back.
4. The output is the window registers. While a beat waits, everything holds.

A strip accepted in cycle t is visible at the output in cycle t+2. The core
accepts one strip per cycle in every phase, including all fill sweeps.

### Lane mapping, all cases

`stored` is the number of rows held per column: 0 in the first sweep, then
`min(stored + P, K-1)`. With `nrows` valid rows in the strip, lanes
`0 .. stored + nrows - K` are valid, and lane 0 is the topmost window that has not
been emitted yet. If no lane is valid, no beat is emitted. This one rule covers
`P >= K` (first band has `P-K+1` lanes), exact fills, `K=7, P=4` (the second fill
sweep emits 2 lanes), and partial last bands.

## Interface of `mkCore`

| Method | Meaning |
|---|---|
| `start(k, p, ic)` | load the configuration, clear control state, begin a frame |
| `put(strip, nrows)`, `in_ready` | one strip; element `i` is row `row0+i`; `nrows` (1..P) rows are inside the image |
| `out_valid`, `out_windows`, `out_mask`, `out_deq` | output beat, stable until taken |
| `idle` | nothing in flight |

- Call `start` before every frame. It drops anything in flight, so wait for `idle`.
- Lane layout for runtime K: element `e` is column `e/K` from the right, row `e%K`
  from the top. Elements `K*K` and above, and masked lanes, are undefined.
- K is 3, 5, 7 or 9 up to `K_MAX`; P is a power of two up to `P_MAX`; `I_c` is
  `K+1` to `IC_MAX`. With `FIXED=1` all three are constants and the arguments of
  `start` are ignored.

**Minimum I_c is K+1**, as in the original. The memory is read when a strip is
accepted and written when that strip leaves the next stage. The next strip cannot
be accepted before that, so at most one write is outstanding, and it is to the
previous column. A read could only meet a pending write to its own column if `I_c`
were 1. Width `K+1` is tested for every K and P, with stalls.

## `mkHardware`

Pins are the same in every configuration: `CLK`, `RST_N` (active low),
`cfg_valid`, `cfg_sel[1:0]` (0 K, 1 P, 2 I_c, 3 start), `cfg_data[15:0]`,
`out_sig[3:0]`. Write K, P and I_c, then 3.

- **Source:** a cellular automaton with one cell per input bit. No bit is a
  constant, copy, inverse or short delay of another (`gen/check_source.py`).
- **Sink:** every window bit, mask bit, `out_valid` and `in_ready` is folded into
  `out_sig` by a registered XOR tree, at most 36 inputs (two LUT6 levels) per
  stage. Lanes are spread over the four bits in Gray-code order, so the copies of a
  pixel in neighbouring lanes cannot cancel. For P < 8 the higher bits carry no
  window data.
- `mkCore`, `mkLine` and `mkMerge` instances carry `(* keep_hierarchy = "yes" *)`.
  `bsc` cannot emit it, so `gen/finish_verilog.py` adds it and checks it.
- The first XOR stage takes the window registers directly. A separate output
  register would duplicate `P*K*K*D` bits outside the core.

## Storage

Declared bits, enforced by the inventory check on every build.

| Structure | Original K=3 P=8 | `3_8` | `9_64` | Why it is needed |
|---|---:|---:|---:|---|
| Overlap memory | 262,144 | 16,384 | 65,536 | `(K-1)*D` by `IC_MAX`, one read and one write per cycle |
| Window registers | 2,048 | 576 | 41,472 | `P*K*K*D`; also the output registers |
| Strip register | - | 64 | 512 | holds the strip for the memory's one-cycle read |
| `inQ`, `shorOut0`, `winQ` | 40,448 | 0 | 0 | removed |
| Four shifter pipelines | 3,604 | 0 | 0 | removed |
| `q0`, `q1`, `qK` | 355 | 0 | 0 | removed |
| Counters, configuration, control | 651 | 54 | 71 | column, rows stored, configuration, valids |
| **Registers and FIFOs** | **47,106** | **694** | **42,055** | |

The original column is counted from Verilog built from the unmodified
`--tb fixed` snapshot at width 128; FIFO pointers are not included.

**Shared column buffer (not applied).** It would hold about `(K-1)*(P+K-1)*D` bits:
160 instead of 576 for `3_8`, and 4,608 instead of 41,472 for `9_64`.

**Vivado partly does this already.** When only one K is possible (`K_MAX = 3`, or
`FIXED=1`), the same pixel in overlapping windows has the same next value, and
Vivado merges those registers to `K*(P+K-1)*D` bits. See
`reports/build_checks.md`. Compare K values within one mode with this in mind: in
configurable mode the K=3 rows are fully merged, the K=5 rows partly, and the K=7 and
K=9 rows hardly at all.

## Realignment

No registered shifter stages remain. All shifts are in whole elements.

| Original instance | Now |
|---|---|
| `shift_left`, `shift_right` | one element multiplexer over the values of `stored` that can occur in an emitting sweep: at most 5 |
| `shift_right2` | one multiplexer over the powers of two up to `P_MAX`, only `(K-1)*D` bits wide |
| `barrel_shift` | removed; it always shifted by 0 |
| column shift in `mkMerge` | per element, a choice only between the K values that use that element |

With `FIXED=1` these become wiring, except one 2-way choice between the first sweep
and later ones when `P >= K`, and for `K=7, P=4`.

## Differences from the Piccolo RTL

- K, P and I_c are runtime values. K up to 9, I_c up to `IC_MAX`, any P < K.
- The input carries P elements instead of P+K-1, plus the row count `nrows`.
- The output has a lane mask, and lanes are `K_MAX*K_MAX*D` bits instead of 256.
- `start` is required before each frame.
- Performance and flow counters, `pw_active`, `kernel` and `mx` are gone.
- Datapath registers and the memory are not reset.
- For the configurations the original supports, windows and order are identical.

## Differences from Section 4 of the paper

- There is no SHOR tree. Columns are wired directly, as in the Piccolo RTL.
- The aggregate is not built by shifting the strip. The strip stays in place and the
  overlap is stored next to it; one multiplexer realigns the result.
- K is limited to 3, 5, 7 and 9, and P is a runtime value too.
- The column counter is in `mkLine` only, and drives both the memory address and the
  suppression of the first `K-1` columns.

## `bsc` flags

`-verilog -u -g mkHardware +RTS -K2000M -RTS -steps-max-intervals 1600000 -cpp -Xcpp -I.`
They come from `window_poc/tb_line_merge_suite.py` and the brief, and were checked
against `bsc -help`. The log is `bsc_log.md` because the repository ignores `*.log`.
Two warnings are accepted, any other fails the build: `G0117` (`start` overrides
`put` in the same cycle, as intended) and `G0024` (a large rule took many
elaboration steps).

These checks and the out-of-context synthesis do not replace a full Vivado run with
place and route.
