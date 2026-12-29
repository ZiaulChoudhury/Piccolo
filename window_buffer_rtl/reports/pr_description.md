# Extract a clean, standalone window-buffer core

- **Branch:** `window-buffer-rtl-clean`, from `tb-pipeline-ii` at `f026e85`
- **Target:** `tb-pipeline-ii`
- All files are under `window_buffer_rtl/`. `window_poc/`, the Piccolo core and the
  checked-in builds are unchanged.

`README.md` has the layout, interfaces, storage tables and differences.
`reports/build_checks.md` has the build and synthesis tables, and
`reports/equivalence.md` the test results and cycle counts before and after.

## Review items

| # | What was wrong | What changed | Evidence |
|---|---|---|---|
| 1 | The wrapper observed 4 bits per window and drove 32 input bits, so Vivado removed most of the datapath. It also started the core with the previous K and P. | Every input bit has its own stimulus. Every output bit, mask, valid and ready reach `out_sig` through a registered XOR tree with a non-cancelling lane mapping. `keep_hierarchy` is on the three instances. `start` carries the configuration. | `gen/check_source.py`; `make smoke`; `mkMerge` flip-flops against `P*K*K*D` in `build_checks.md` |
| 2 | `K=7, P=4` lost output rows, and the checker allowed it. | One lane rule for every phase; the sweep that completes the fill emits its complete lanes. The allowance is gone. | Exact window count and order for every K and P |
| 3 | `mkMerge` was wired for `K_MAX`. `--fixed` changed a comment. | Runtime K in `mkMerge`. Fixed mode makes K, P and I_c constants. All shifts are element multiplexers over only the values that occur. | `reconfigure` and `fixed` tests; `9_8` against `9_8_fixed` in `build_checks.md` |
| 4 | The mask ignored partial bands and was never checked. | `nrows` enters with each strip; the mask is derived from it. | The mask is compared on every beat |
| 5 | Queues duplicated the windows, `drained` never became true, later fill sweeps took two cycles per strip. | No queues. One strip register and the window registers. `idle` replaces `drained`. One cycle per strip in every phase. | Inventory check; II = 1 check |
| 6 | Weak checker, no stalls, no reconfiguration, no direct comparison, exit code always 0. | New testbench and checker, 38 tests, nonzero exit on failure, checker self-test. | `equivalence.md` |
| 7 | Library modules came from an absolute path. | Copied into each folder and listed in `files.f`. The manifest has instance paths, clock, reset and memory size. | Synthesis reads only `files.f` |
| 8 | The parser printed table separators and used the top row. | Reads the `mkCore` row, with LUT, LUTRAM, SRL, FF, RAMB36 and RAMB18 columns. | `reports/synth_results.csv` |
| 9 | Reports disagreed with the code. | Rewritten; the tables are generated from measured files. | `reports/make_reports.py` |

## Points for the reviewer

- **Vivado merges overlapping windows when only one K is possible.** That is the case
  for `K_MAX = 3` and for fixed mode. Those rows have about `K*(P+K-1)*D` window
  flip-flops. In configurable mode K=5 is partly merged, and K=7 and K=9 stay close to
  `P*K*K*D`. Flip-flop growth with K in configurable mode is therefore not like for like.
- `start` is needed before every frame. The original kept its state between frames.
- `out_mask` and masked lanes are only meaningful while `out_valid` is high.
- The first XOR stage of `mkHardware` takes the window registers directly instead of a
  separate output register, which would have added `P*K*K*D` flip-flops to the wrapper.

## Differences from the brief

- The brief asks for the memory output and pipeline registers to be justified: there is
  one, the strip register, which waits for the one-cycle memory read.
- Its repository description matched the code. Section 5.4 lists the fill limits of the
  original correctly; all of them are lifted here.

## Not done

- Verilator and Yosys are not installed, so they were not run. Vivado and `xsim` cover
  missing modules, multiple drivers, latches and combinational loops.
- No place and route, and no power analysis. The synthesis results are preliminary.
- The original core was not synthesized, so there is no before/after area table for it.
- The pull request has to be opened by hand: `gh` is not installed on this machine.
