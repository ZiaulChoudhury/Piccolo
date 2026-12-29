# Window buffer area measurement

Area of the window buffer inside Piccolo: `mkLine` and `mkMerge`, cleaned up,
validated, and synthesized from the exact Verilog that was validated. 16 entries:
K in {3, 5, 7, 9}, P in {4, 16, 64, 256}, 8-bit elements, image width 2048. K, P and
the width are fixed in each entry.

Results are in `results.csv` and `REPORT.md`.

## Commands

```
make -C wb_area entry K=5 P=16     # one entry: generate, validate, wrap, synthesize
make -C wb_area all                # all 16, small to large P; finished ones are kept
make -C wb_area soc                # only the validation of (3,4) inside Piccolo
make -C wb_area results            # rebuild results.csv and the table in REPORT.md
```

An entry that fails a check is not synthesized. Its row in `results.csv` has no
values and gives the reason.

Tools in `PATH`: `bsc`, `verilator`, `vivado`, `xvlog`/`xelab`/`xsim`, and Python 3.8 or
later (`make PYTHON=python3.11` to choose one). `soc` and `(3,4)` also need what
`sdk/piccolo-clang` and `sdk/piccolo-run` need. Verilator 5.008 crashes on the SoC;
5.020 works. If the linker cannot find `libatomic`, set `LDFLAGS=-L<dir>`.

Single steps:

```
python3 wb_area/gen_clean.py 3 4 --width 2048 --out wb_area/entries/3_4/src
python3 wb_area/gen_top.py 3 4 --width 2048 --out wb_area/entries/3_4
python3 wb_area/flow.py 3 4 --no-synth
vivado -mode batch -source wb_area/synth.tcl -tclargs wb_area/entries/3_4 xcvu9p-flga2104-2L-e
```

To build Piccolo with the cleaned buffer by hand, pass
`WINDOW_LB=../wb_area/entries/3_4/src LPACE=0` to the Makefile in
`builds/RV32ACIMU_Piccolo_verilator`.

## Files

| Path | Content |
|---|---|
| `src/linebuffer.bsv`, `src/merger.bsv` | The cleaned modules. The same text serves every entry. |
| `gen_clean.py` | Writes `params.bsvh` and copies the two modules. |
| `gen_top.py` | Writes `wb_synth_top.v`, `files.f` and `constraints.xdc`. |
| `soc_validate.sh` | Builds Piccolo with (3,4), runs `sdk/examples/window_poc_quick.c`, then runs it with an injected fault that must be caught. |
| `flow.py` | Everything for one entry. |
| `tb/` | Standalone testbench, checker, and the smoke test of the wrapped top. |
| `synth.tcl` | Synthesis and reports. |
| `results.py` | Reads the reports into `results.csv` and `REPORT.md`. |
| `entries/K_P/` | `src/`, `rtl/`, `manifest.txt` (SHA-256), `validation.txt`, `status.txt`, `reports/`. |

`rtl/` is committed for (3,4) and (9,64). `flow.py` rebuilds it for the others, and
the hashes in `manifest.txt` identify it.

## What is checked before synthesis

1. (3,4) only: all 12,276 windows arrive through `win.get` in Piccolo, the first
   and last 4 beats of both sweeps are compared pixel by pixel, and an injected
   fault is caught.
2. (3,4) only: a standalone compile with the same `bsc` flags gives the same
   `mkLine.v` and `mkMerge.v` as the Piccolo build.
3. `bsc` reports no rule that can never fire, and its schedule (`-show-schedule`)
   shows no rule blocked by another.
4. The overlap memory is (K-1)*8 bits by 2048, a beat is K*K*8*P bits, and only
   the expected registers exist.
5. The Verilog itself is simulated at width 2048 with random power-up values, two
   frames, two output sweeps each, once free-running and once with random stalls
   on both sides. Every window is compared up to P = 16. For P = 64 and 256 the
   first and last 4 beats of each output sweep are compared and all beats are
   counted. The free-running case must give one beat per cycle inside a band.
6. The wrapped top is simulated in xsim, where unwritten state is X: the outputs
   toggle, are never X, and no two input bits are equal or inverted copies.
