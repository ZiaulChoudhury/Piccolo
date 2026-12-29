# Window buffer area measurement

FPGA area of the window buffer in the Piccolo RISC-V core: the modules `mkLine` and
`mkMerge`. Both were cleaned up, validated, and synthesized from the Verilog that was
validated.

There are 16 entries: K in {3, 5, 7, 9} and P in {4, 16, 64, 256}, with 8-bit elements
and an image width of 2048. K, P and the width are fixed in each entry.

| | |
|---|---|
| Results | [`results.csv`](results.csv), and with explanations in [`REPORT.md`](REPORT.md) |
| Verilog | `entries/<K>_<P>/rtl/` |
| Vivado reports | `entries/<K>_<P>/reports/` |
| Validation logs | `entries/<K>_<P>/validation.txt`, and for (3,4) `soc_validation.txt` |

This file answers three questions:

1. [Is this the `mkLine` + `mkMerge` that Piccolo runs?](#1-is-this-the-mkline--mkmerge-that-piccolo-runs)
2. [Which validation was run, and what did it check?](#2-which-validation-was-run-and-what-did-it-check)
3. [What was not validated?](#3-what-was-not-validated)

After that come the [commands](#4-commands) and the [files](#5-files).

## 1. Is this the `mkLine` + `mkMerge` that Piccolo runs?

| Entry | Answer |
|---|---|
| (3,4) | **Yes, the same files.** The three Verilog files that ran in the Piccolo simulation are the ones Vivado read. Their SHA-256 hashes match. |
| Other 15 | **Same source code, not run inside Piccolo.** `linebuffer.bsv` and `merger.bsv` are the same two files as in (3,4), byte for byte. Only the sizes in `params.bsvh` differ. |

**The cleaned buffer is not Piccolo's default.** The Makefile in
`builds/RV32ACIMU_Piccolo_verilator` still selects an older snapshot
(`WINDOW_LB ?= lb_4x4_k3_p4`). Piccolo runs the buffer measured here when it is built
like this:

```
make WINDOW_LB=../wb_area/entries/3_4/src LPACE=0 compile
```

### The chain for (3,4)

`soc_validate.sh` and `flow.py` do these steps and stop at the first mismatch.

1. `gen_clean.py` writes `entries/3_4/src/`.
2. The normal Piccolo Makefile compiles the whole SoC from that folder. This produces
   `mkLine.v` and `mkMerge.v`. The only library module they use is `BRAM2.v`, from
   `src_bsc_lib_RTL/`, where the SoC build also takes it from.
3. Verilator builds the simulator from those files, and the test program runs on it.
4. The three files are copied out unedited. Their hashes go into
   `entries/3_4/soc_validation.txt`, next to the test result.
5. `flow.py` accepts the copies only if that log says PASS and the hashes match.
6. The same files are simulated again in the standalone test.
7. The hashes go into `entries/3_4/manifest.txt`.
8. Vivado reads the files named in `files.f`: these three and the synthesis wrapper.
   The hashes are taken before and after synthesis and must not change.

### The connection between the two modules is also the same

In Piccolo, the rule `rl_line_to_merge` moves a vector from `mkLine` to `mkMerge` when
both are ready. For synthesis, `wb_core` in `wb_synth_top.v` does the same:

| | Piccolo (`mkWindowBuffer.v`) | Synthesis (`wb_core`) |
|---|---|---|
| Transfer when | `mx$RDY_put && px$RDY_get` | `line_ready && merge_ready` |
| Data | `mx$put_datas = px$get` | `vector` |
| Enables | `px$EN_get` and `mx$EN_put`, both the transfer | `EN_get` and `EN_put`, both `move` |

The Piccolo lines are copied from the build into `soc_validation.txt`.

The surroundings differ. In Piccolo the strips come from the data cache and the CPU
reads the windows. For synthesis, a pseudo-random source and an XOR reduction take their
place. Both are outside `wb_core` and are not counted in the results.

### The other 15 entries

- `linebuffer.bsv` and `merger.bsv` have the same hash in all 16 entries.
- They are compiled with the `bsc` options of the Piccolo build. Additional options only
  raise compiler limits and print the schedule.
- For (3,4), this standalone compile gives the same `mkLine.v` and `mkMerge.v` as the
  Piccolo build, byte for byte. So compiling outside Piccolo does not change the RTL.
- The Verilog that was simulated is the Verilog that was synthesized, with the same hash
  check before and after Vivado.

### Check it yourself

```
make -C wb_area verify
```

This needs `bsc` only. It generates and compiles all 16 entries again and compares every
file with the hashes recorded before synthesis. The committed output is
[`verification.txt`](verification.txt): 16 of 16 entries are the same.

## 2. Which validation was run, and what did it check?

| Test | Entries | Runs on |
|---|---|---|
| A. Inside Piccolo | (3,4) | the whole SoC in Verilator |
| B. Standalone | all 16 | the synthesized `mkLine.v` + `mkMerge.v` in Verilator |
| C. Structure | all 16 | the text of the Verilog and the `bsc` schedule |
| D. Synthesis wrapper | all 16 | the complete synthesized top in xsim |
| E. Planted faults | (3,4), (7,4) | broken copies of the Verilog; test B must fail |
| F. Old buffers | two old snapshots | Piccolo with the changed CPU wrapper |

An entry that fails B, C or D (or A for (3,4)) is not synthesized. All 16 passed.

### A. Inside Piccolo

The program `sdk/examples/window_poc_quick.c` runs on the simulated CPU. It writes two
sweeps of strips (8 rows of 2048 pixels) to memory, starts the buffer with `win.start`,
and reads every window with `win.get` while the stream runs. It checks:

- exactly 12,276 windows arrive (2 x 2046 in the first sweep, 4 x 2046 in the second),
  and none is left over;
- the hardware counters show 4096 strips and 4092 beats, and completion is reported;
- every pixel of the first 4 and last 4 beats of both sweeps is correct (48 windows).
  The second sweep can only be right if the overlap memory works across the full width;
- nothing times out.

The program is then run with one received pixel deliberately corrupted, and must
fail. It did. The build also fails if `bsc` reports a rule that can never fire. Log:
[`entries/3_4/soc_validation.txt`](entries/3_4/soc_validation.txt).

### B. Standalone

`tb/TbLineMerge.bsv` feeds two frames with different pixels, with `clean_line` and
`clear_state` between them, as the CPU wrapper does. `tb/check.py` works out the expected
windows from the image alone, without using the design. It checks:

- **Data.** Each compared window has the right K x K pixels in the right order.
- **Count.** The number of strips accepted and beats produced is exact. In the reference,
  every window of the image appears exactly once.
- **Throughput.** Inside a band, one beat per cycle. Between bands, exactly K-1 idle
  cycles.
- **Backpressure.** A second run pauses the input and the output in a pseudo-random
  pattern (about 1 in 4 and 1 in 2 cycles). Data and counts must still be exact.
- **Power-up.** Registers and memory start with random values, so a result cannot depend
  on a value that was never written.

Every entry was run twice, free-running and with pauses. The numbers are per run:

| K | P | Sweeps per frame | Beats | Windows produced | Windows compared | Cycles per beat | Idle between bands |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 3 | 4 | 2 | 8,184 | 24,552 | 24,552 | 1 | 2 |
| 5 | 4 | 3 | 8,176 | 32,704 | 32,704 | 1 | 4 |
| 7 | 4 | 3 | 8,168 | 24,504 | 24,504 | 1 | 6 |
| 9 | 4 | 4 | 8,160 | 32,640 | 32,640 | 1 | 8 |
| 3 | 16 | 2 | 8,184 | 122,760 | 122,760 | 1 | 2 |
| 5 | 16 | 2 | 8,176 | 114,464 | 114,464 | 1 | 4 |
| 7 | 16 | 2 | 8,168 | 106,184 | 106,184 | 1 | 6 |
| 9 | 16 | 2 | 8,160 | 97,920 | 97,920 | 1 | 8 |
| 3 | 64 | 2 | 8,184 | 515,592 | 2,016 | 1 | 2 |
| 5 | 64 | 2 | 8,176 | 506,912 | 1,984 | 1 | 4 |
| 7 | 64 | 2 | 8,168 | 498,248 | 1,952 | 1 | 6 |
| 9 | 64 | 2 | 8,160 | 489,600 | 1,920 | 1 | 8 |
| 3 | 256 | 2 | 8,184 | 2,086,920 | 8,160 | 1 | 2 |
| 5 | 256 | 2 | 8,176 | 2,076,704 | 8,128 | 1 | 4 |
| 7 | 256 | 2 | 8,168 | 2,066,504 | 8,096 | 1 | 6 |
| 9 | 256 | 2 | 8,160 | 2,056,320 | 8,064 | 1 | 8 |

Up to P = 16, every window is compared. For P = 64 and 256, the first 4 and last 4 beats
of each output sweep are compared and all beats are counted. When P < K, more sweeps are
needed because the first ones only fill the buffer; each entry runs until two sweeps have
produced windows.

### C. Structure

- The overlap memory is (K-1)*8 bits by 2048 words, and a beat is K*K*8*P bits.
- The only registers are the strip, the windows, one column counter per module, the sweep
  counter and the valid bits. There are no performance counters and no print statements.
- `bsc` reports no rule that can never fire, and no rule is blocked by another.

### D. Synthesis wrapper

`wb_synth_top` runs for 12,000 cycles in xsim, where anything not yet written is X.

- The four output bits toggle and are never X.
- No two input bits are equal or inverted copies, checked over 1,000 cycles. Otherwise
  Vivado could merge logic that belongs to the buffer.
- The output reduction is built so that copies of a pixel in neighbouring windows cannot
  cancel. `gen_top.py` checks this for each entry.

### E. Planted faults

A test is only worth something if it can fail. Six faults were put into copies of
`mkLine.v` and `mkMerge.v`: a wrong overlap bit in the last column, an overlap FIFO that is
one column short, a late memory read, a beat one column early, and a waiting beat or strip
that is overwritten. Test B caught all six for both (3,4) and (7,4). The last two only
matter when something waits, so only the run with pauses catches them, as expected.
Log: [`tb/planted_faults.txt`](tb/planted_faults.txt).

### F. Old buffers

`src_Core/CPU/WindowBuffer.bsv` was changed: it now holds the counters that used to be in
`mkLine` and `mkMerge`. To show that this broke nothing, the existing test
`window_poc_drain.c` was run in Piccolo with the old snapshots `lb_16x16_k3_p4` and
`lb_16x16_k3_p8`. All 196 windows are correct in both.
Log: [`soc_old_snapshots.txt`](soc_old_snapshots.txt).

## 3. What was not validated?

- Only (3,4) was run inside Piccolo. For the others the evidence is the shared source and
  tests B, C and D.
- Piccolo's CPU wrapper cannot serve P = 64 or 256, because it counts the windows of a beat
  in 6 bits. The measured modules are not affected.
- For P = 64 and 256, the beats in the middle of a sweep are counted, not compared.
- Test A shows correct data, not throughput: the CPU reads windows much more slowly than
  the buffer makes them. Throughput comes from test B.
- The netlist after synthesis was not simulated. There was no place-and-route and no power
  analysis.

## 4. Commands

```
make -C wb_area entry K=5 P=16     # one entry: generate, validate, wrap, synthesize
make -C wb_area all                # all 16, small to large P; finished ones are kept
make -C wb_area soc                # test A only
make -C wb_area faults             # test E
make -C wb_area verify             # is the synthesized RTL the RTL of these sources?
make -C wb_area results            # rebuild results.csv and the table in REPORT.md
```

An entry that fails has no values in `results.csv`, and its row gives the reason.

Needed in `PATH`: `bsc`, `verilator`, `vivado`, `xvlog`/`xelab`/`xsim`, and Python 3.8 or later
(`make PYTHON=python3.11` chooses one). Test A, and therefore entry (3,4), also needs what
`sdk/piccolo-clang` and `sdk/piccolo-run` need. Verilator 5.008 crashes on the SoC; 5.020
works. If the linker cannot find `libatomic`, set `LDFLAGS=-L<dir>`.

Single steps:

```
python3 wb_area/gen_clean.py 3 4 --width 2048 --out wb_area/entries/3_4/src
python3 wb_area/gen_top.py 3 4 --width 2048 --out wb_area/entries/3_4
python3 wb_area/flow.py 3 4 --no-synth
vivado -mode batch -source wb_area/synth.tcl -tclargs wb_area/entries/3_4 xcvu9p-flga2104-2L-e
```

## 5. Files

| Path | Content |
|---|---|
| `src/linebuffer.bsv`, `src/merger.bsv` | `mkLine` and `mkMerge`. The same text serves every entry. |
| `gen_clean.py` | Writes `params.bsvh` and copies the two modules. |
| `gen_top.py` | Writes `wb_synth_top.v`, `files.f` and `constraints.xdc`. |
| `soc_validate.sh` | Test A. Restores the files under `builds/` afterwards. |
| `flow.py` | Everything for one entry: tests B, C, D, manifest, synthesis. |
| `verify.py`, `verification.txt` | The check of section 1, and its output. |
| `tb/` | Testbench and checker of B, smoke test of D, planted faults of E. |
| `synth.tcl` | Synthesis and reports. |
| `results.py` | Reads the reports into `results.csv` and `REPORT.md`. |
| `entries/<K>_<P>/` | `src/`, `rtl/`, `manifest.txt` (SHA-256), `validation.txt`, `status.txt`, `reports/`. |

`rtl/` holds the exact Verilog that Vivado read, for all 16 entries: `mkLine.v`,
`mkMerge.v`, `BRAM2.v` and the synthesis wrapper `wb_synth_top.v`. `manifest.txt` has the
hashes.
