# Cleanup report: `release-one`

Base: `main` at `321ca0e36c2520d32a9db510aa8cbceda158d611`. This is a cleanup. Apart from the default configuration and the throughput fix described below, hardware behavior is unchanged.

## What changed compared with main

| | `main` | `release-one` |
|---|---|---|
| Default configuration | W=4, K=3, P=4 (`lb_4x4_k3_p4`) | W=16, K=3, P=8 |
| Window-buffer source | Checked-in snapshot with an older `mkMerge`, and a `load_steady_state` rule without the `cx0 >= image_width` guard | Generated at build time from one set of templates |
| Strip pacing (`LPACE`) | 12 idle cycles between strips in the default snapshot | 0 |
| Throughput fix | Only with `--tb fixed`, never in a default build | Always on |

**Throughput fix.** On `main`, all pipeline rules in `mkMerge` signal activity on one shared `PulseWire`, so only one stage can fire per cycle and a beat comes out every 4 cycles. `mkLine` has the same conflict. The generator now gives each rule its own wire, and a beat can come out every cycle. The datapath is the same. Busy counters read lower than on `main` because stages now overlap.

## Paths

| Path | Action | Reason |
|---|---|---|
| `LICENSE`, `src_bsc_lib_RTL/` | Kept | License; Verilator needs the primitives |
| `.gitignore` | Updated | Ignores `build/` |
| `README.md` | Replaced | Describes this branch, with the instruction table from `window_isa.md` |
| `SETUP.md`, `piccolo_experiments.md` | Removed | Old build layout; experiment log |
| `src_Core/` | Kept, cleaned | Removed `Debug_Module/Test/`, `PLIC/Test_PLIC.bsv`, `PLIC/Makefile` |
| `src_Testbench/Top/` | Kept | Removed `Makefile` |
| `src_Testbench/SoC/` | Trimmed | Removed `AXI4_Accel.bsv`, `AXI4_Accel_IFC.bsv`, `Accel_Dummy/`, `Boot_ROM_Generator/`, and `Timer.bsv` (nothing imports it) |
| `src_Testbench/Fabrics/AXI4/` | Trimmed | Removed `AXI4_Mem_Model.bsv` and `Unit_Test/` |
| `src_Testbench/Fabrics/AXI4_Lite/`, `Adapters/`, `README_Fabrics.txt` | Removed | Not used by this build. `AXI4_Lite_Types` is imported only under options this build does not set. |
| `src_Testbench/gdbstub_tcp_tcp/`, `src_SSITH_P1/` | Removed | GDB stub; FPGA integration |
| `builds/` | Replaced by `Makefile` | Kept only `builds/Resources/Verilator_resources/`, which the Makefile uses |
| `Tests/`, `sdk/` | Removed | Used from `main` for verification only |
| `window_poc/` | Replaced | Now `gen_window_buffer.py` (from `gen_lb_snapshot.py`) and `templates/` (from `lb_16x16_k3_p8`). Removed all `lb_*` snapshots, testbenches, scripts and logs. `WinVecConsumer.bsv` is kept unchanged from `main`. |
| `doc/known_limits.md`, `CLEANUP_REPORT.md` | Added | |

## Changes inside the core

- **`WindowBuffer.bsv`**
  - Removed the `put#`, `launch start`, `freeze` and `cfg done` prints. Error prints stay.
  - Kept the vector drain mode (`WIN_DRAIN_VECTOR`, `fn_drain_vector`, `fn_drain_ready`, `rl_vec_drain`) and the meaning of `win.stat` selector 10. Commit `ab06c01` removed them by mistake; a later commit restored them from `main`. `fn_drain_vector` now has no caller, because only the removed `cfg done` print used it.
  - Removed `rg_put_count`, which only the prints read.
  - Removed the `LPACE = SHIFT + 2` fallback. `params.bsvh` always defines `LPACE`.
  - The conversion of a 64-bit beat to a strip now works for every strip width. Before, widths of 40 and 56 bits did not compile (K=3 P=3, K=3 P=5, K=4 P=4).
  - `win.get` now handles windows that fit in one 32-bit chunk (K=2). Before, it would have returned a second, invalid chunk. K >= 3 is unchanged.
- **`CPU_Stage2.bsv`, `CPU_Globals.bsv`:** comments only. They mentioned `win.put` and rules that do not exist.
- **`SoC_Top.bsv`, `SoC_Fabric.bsv`, `SoC_Map.bsv`:** removed the `INCLUDE_ACCEL0` blocks and the unused `accel0` constants.
- **Generator**
  - Removed `--tb`, `--height`, the `baseline` option and the `TB_*` macros.
  - Limits are named constants, and unsupported configurations stop the build.
  - Two checks are stricter than on `main`: P > 32 and K=4 P=1 are now rejected, because `WindowBuffer.bsv` cannot run them.
- **Templates and generated `mkMerge`:** comments only.

## Verification

Tools: bsc 2023.01-6-g034050db, Verilator 5.042, clang/lld for RV32IMAC. The baseline is `main` with `--tb fixed` sources and `LPACE=0`. The same program binaries ran on both trees.

### Window-buffer checks in the SoC

| W, K, P | Check | Baseline | Release | Baseline cycles | Release cycles |
|---|---|---|---|---:|---:|
| 16, 3, 4 | drain | pass | pass | 100,116 | 100,116 |
| 16, 3, 4 | drain, random stalls | pass | pass | 115,686 | 115,686 |
| 16, 3, 8 | drain | pass | pass | 100,530 | 100,530 |
| 16, 3, 8 | drain, random stalls | pass | pass | 115,777 | 115,777 |
| 16, 3, 16 | drain | pass | pass | 100,399 | 100,399 |
| 16, 3, 16 | drain, random stalls | pass | pass | 115,562 | 115,562 |
| 16, 3, 8 | drain, adapted test | pass | pass | 100,530 | 100,530 |
| 16, 3, 8 | drain, adapted test, random stalls | pass | pass | 115,767 | 115,767 |
| 16, 5, 8 | drain, adapted test | pass | pass | 177,837 | 177,837 |
| 16, 5, 8 | drain, adapted test, random stalls | pass | pass | 201,952 | 201,952 |
| 32, 5, 16 | drain, adapted test | pass | pass | 662,428 | 662,428 |
| 32, 5, 16 | drain, adapted test, random stalls | pass | pass | 761,274 | 761,274 |
| 16, 3, 8 | 128-frame stress | pass | pass | 3,020,012 | 3,020,012 |
| 16, 3, 8 | injected bad pixel | fails, as required | fails, as required | 103,856 | 103,856 |
| 16, 3, 8 | illegal instructions | pass | pass | 4,429 | 4,429 |

The simulation logs of each pair are identical, including every counter value, after dropping the removed prints and the simulation speed. The adapted test is a temporary copy of `window_poc_drain.c` that reads `(K*K+3)/4` chunks per window. The original handles only K=3.

These runs were made before the vector drain mode was restored. After the restore, all checks for (16, 3, 8) and (16, 5, 8) were rerun in scalar mode on both trees. Every result and cycle count is the same as in the table.

### Vector drain mode

Built with `WIN_DRAIN_MODE=vector` on both trees. The consumer is a simulation model (`window_poc/WinVecConsumer.bsv`), so these runs check the windows it receives, not a hardware consumer. Verified configurations: (16, 3, 4), (16, 3, 8) and (16, 3, 16).

| W, K, P | Check | Baseline | Release | Baseline cycles | Release cycles |
|---|---|---|---|---:|---:|
| 16, 3, 4 | drain | pass | pass | 68,571 | 68,571 |
| 16, 3, 4 | drain, random stalls | pass | pass | 68,571 | 68,571 |
| 16, 3, 4 | drain, slow consumer | pass | pass | 68,571 | 68,571 |
| 16, 3, 4 | 128-frame stress | pass | pass | 967,771 | 967,771 |
| 16, 3, 4 | 128-frame stress, random stalls | pass | pass | 967,767 | 967,767 |
| 16, 3, 4 | 128-frame stress, slow consumer | pass | pass | 969,307 | 969,307 |
| 16, 3, 8 | drain | pass | pass | 69,250 | 69,250 |
| 16, 3, 8 | drain, random stalls | pass | pass | 69,250 | 69,250 |
| 16, 3, 8 | drain, slow consumer | pass | pass | 69,250 | 69,250 |
| 16, 3, 8 | 128-frame stress | pass | pass | 861,468 | 861,468 |
| 16, 3, 8 | 128-frame stress, random stalls | pass | pass | 861,468 | 861,468 |
| 16, 3, 8 | 128-frame stress, slow consumer | pass | pass | 861,468 | 861,468 |
| 16, 3, 16 | drain | pass | pass | 69,108 | 69,108 |
| 16, 3, 16 | drain, random stalls | pass | pass | 69,108 | 69,108 |
| 16, 3, 16 | drain, slow consumer | pass | pass | 69,108 | 69,108 |
| 16, 3, 16 | 128-frame stress | pass | pass | 847,760 | 847,760 |
| 16, 3, 16 | 128-frame stress, random stalls | pass | pass | 847,760 | 847,760 |
| 16, 3, 16 | 128-frame stress, slow consumer | pass | pass | 847,760 | 847,760 |

- The checks come from `main`'s `window_poc/drain_modes_validate.sh`. The slow-consumer runs and the stalled stress runs were added, and every check was run for all three values of P. The script's 128x128 vector runs were not made.
- A pass means that the program reports the right window count and stream checksum, and that `check_vec_dump.py` finds every window and sum correct in the dump files.
- The dump files of each pair are byte-identical, and so are the logs after the filtering described above.
- The script's check of the busy counters expects 80 and 128, the values without the throughput fix. With the fix they differ, so they were compared between the two trees instead, and they match.
- Most stalled runs take as many cycles as the unstalled ones: the consumer still keeps up with the input, so the stalls do not reach the program. Only the P=4 stress runs show a difference.
- A `win.cfg` issued right after `win.start` with a slow consumer loses the last 8 of 196 windows on both trees. See `doc/known_limits.md`.

### ISA regression (W=16, K=3, P=8)

`Tests/Run_regression.py` with RV32ACIMU: 67 of 67 pass on both trees, with identical logs and cycle counts. This was run in scalar mode before the vector drain mode was restored, and was not repeated.

### Builds

- All five scalar configurations and all three vector configurations build on both trees, and no module has a "can never fire" warning. After the restore, the scalar builds for (16, 3, 8) and (16, 5, 8) were repeated.
- Each of the first four commits was built. The first three were built but not simulated.

### Generated sources

For 144 configurations, the release generator's output equals `main`'s `--tb fixed` output apart from comments and `TB_*` macros. They include every standalone-suite configuration that both generators accept.

### Extra configurations, release only

Adapted drain test. There is no baseline run, so these show correct windows, not equal cycle counts.

| W, K, P | drain | drain, random stalls |
|---|---|---|
| 16, 3, 2 | pass | pass |
| 16, 5, 4 | pass | pass |
| 15, 3, 3 | pass | pass |
| 15, 3, 5 | pass | pass |
| 16, 4, 4 | pass | pass |
| 16, 2, 4 | pass | pass |
| 16, 4, 8 | pass | pass |
| 64, 3, 32 | pass | pass |

### Standalone suite on main

`window_poc/run_tb_line_merge.sh`: 58 of 58 runs pass and 3 unsupported cases are skipped. Results of the 29 `fixed` runs, all with one beat per cycle inside a strip and no wrong windows:

| Image | K | P | Total cycles | Cycles with output | Efficiency |
|---|---:|---:|---:|---:|---:|
| 128x128 | 3 | 2 | 8,218 | 7,938 | 96.59% |
| 128x128 | 3 | 4 | 4,122 | 4,032 | 97.82% |
| 128x128 | 3 | 8 | 2,074 | 2,016 | 97.20% |
| 128x128 | 3 | 16 | 1,050 | 1,008 | 96.00% |
| 128x128 | 5 | 4 | 4,122 | 3,844 | 93.26% |
| 128x128 | 5 | 8 | 2,074 | 1,984 | 95.66% |
| 128x128 | 5 | 16 | 1,050 | 992 | 94.48% |
| 13x13 | 3 | 8 | 52 | 22 | 42.31% |
| 14x14 | 3 | 8 | 54 | 24 | 44.44% |
| 16x16 | 3 | 8 | 58 | 28 | 48.28% |
| 32x32 | 3 | 8 | 154 | 120 | 77.92% |
| 64x64 | 3 | 8 | 538 | 496 | 92.19% |
| 224x224 | 3 | 8 | 6,298 | 6,216 | 98.70% |
| 256x256 | 3 | 8 | 8,218 | 8,128 | 98.90% |
| 512x512 | 3 | 8 | 32,794 | 32,640 | 99.53% |
| 640x480 | 3 | 8 | 38,426 | 38,280 | 99.62% |
| 13x13 | 5 | 8 | 52 | 18 | 34.62% |
| 14x14 | 5 | 8 | 54 | 20 | 37.04% |
| 16x16 | 5 | 8 | 58 | 24 | 41.38% |
| 32x32 | 5 | 8 | 154 | 112 | 72.73% |
| 64x64 | 5 | 8 | 538 | 480 | 89.22% |
| 224x224 | 5 | 8 | 6,298 | 6,160 | 97.81% |
| 256x256 | 5 | 8 | 8,218 | 8,064 | 98.13% |
| 512x512 | 5 | 8 | 32,794 | 32,512 | 99.14% |
| 640x480 | 5 | 8 | 38,426 | 38,160 | 99.31% |
| 128x129 | 3 | 8 | 2,202 | 2,142 | 97.28% |
| 128x130 | 3 | 8 | 2,202 | 2,142 | 97.28% |
| 128x132 | 3 | 8 | 2,202 | 2,142 | 97.28% |
| 128x135 | 3 | 8 | 2,202 | 2,142 | 97.28% |

## Left as is

- Unused items in the window-buffer sources (listed in `doc/known_limits.md`), so that the generated sources match `main`.
- `src_Core` and `src_Testbench` still contain code for options this build does not set, such as `INCLUDE_GDB_CONTROL` and RV64. It is stock Piccolo code.
- The hang when `win.cfg` is issued with too many unread windows. It exists on `main` too and is documented as a limit.
- The loss of the last windows when `win.cfg` is issued before a slow vector consumer has taken them. It exists on `main` too and is documented as a limit.
