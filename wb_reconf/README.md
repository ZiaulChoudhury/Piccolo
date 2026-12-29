# Piccolo with a runtime-reconfigurable window buffer

The window size K and the image width W are set by software, between frames, with
`win.cfg`. P, the number of windows per beat, is fixed at 16. Elements are 8 bits.

| Setting | Values | Hardware sized for |
|---|---|---|
| K | 3, 5, 7, 9 | 9 |
| W | K+1 to 2048 | 2048 |
| P | 16, fixed | 16 |

The whole core, `mkCore`, was synthesized three times: stock Piccolo, Piccolo with the
fixed K=9 buffer of `wb_area/`, and Piccolo with this buffer. Results and explanations are
in [`REPORT.md`](REPORT.md), the numbers alone in [`results.csv`](results.csv).

## Using it from software

```c
#include "window_intrin.h"

__win_cfg_kw(K, W);              // new frame, K in rs1 and W in rs2
__win_start(strips, 2 * W * S);  // S sweeps; two 64-bit words per strip, lowest byte = top row
...
uint32_t chunk = __win_get_chunk();   // ceil(K*K/4) times per window
```

- **Valid settings.** K is 3, 5, 7 or 9, and K+1 <= W <= 2048. All 32 bits of both
  registers are checked.
- **Invalid settings.** The buffer is still reset for a new frame, but **K and W keep their
  current values**. This includes `win.cfg x0, x0`, which is what the old `__win_cfg` issues,
  so existing programs still run and use the current K and W.
- **After reset** K = 3 and W = 2048.
- `win.cfg` waits until the previous stream is finished. Windows that were not read yet are
  dropped.
- **Order of the windows.** The first sweep of a frame gives 16-K+1 windows per column, later
  sweeps 16, top to bottom. There are W-K+1 columns per sweep.
- **A window** is read as ceil(K*K/4) words: 3, 7, 13 or 21. Byte x*K+y is column x counted from
  the newest, row y from the top. The unused bytes of the last word are 0.

Only the scalar drain (`WIN_DRAIN_MODE=scalar`, the default) is supported.

## Commands

```
python3 wb_reconf/run.py validate              # build and test all three cores
python3 wb_reconf/run.py synth                 # synthesize them, only if the tests passed
python3 wb_reconf/run.py results               # results.csv and the table in REPORT.md
python3 wb_reconf/tb/planted_faults.py         # the standalone test must catch planted faults
```

`validate` and `synth` also take the names of single builds: `stock`, `fixed`, `reconf`.

Needed in `PATH`: `bsc`, `verilator`, `vivado`, and Python 3.8 or later, plus what
`sdk/piccolo-clang` needs. Set `PICCOLO_ELF_TO_HEX` if `Tests/elf_to_hex/elf_to_hex` is not
built. Verilator 5.008 crashes on the SoC; 5.020 works. If the linker cannot find `libatomic`,
set `LDFLAGS=-L<dir>`. The stock build needs the git history, because it takes the original core
from commit `7b5a885`.

By hand, for the reconfigurable core:

```
make -C builds/RV32ACIMU_Piccolo_verilator full_clean
make -C builds/RV32ACIMU_Piccolo_verilator WINDOW_LB=../wb_reconf/src LPACE=0 compile
rm -rf builds/RV32ACIMU_Piccolo_verilator/obj_dir builds/RV32ACIMU_Piccolo_verilator/exe_HW_sim
make -C builds/RV32ACIMU_Piccolo_verilator WINDOW_LB=../wb_reconf/src LPACE=0 simulator
cd sdk && ./piccolo-clang -O2 examples/window_poc_reconf.c -o /tmp/reconf.elf && ./piccolo-run /tmp/reconf.elf
```

This changes tracked files under `builds/`. `git checkout -- builds/RV32ACIMU_Piccolo_verilator/Verilog_RTL`
restores them; `run.py` does so by itself.

## Files

| Path | Content |
|---|---|
| `src/linebuffer.bsv`, `src/merger.bsv`, `src/params.bsvh` | `mkLine` and `mkMerge` |
| `../src_Core/CPU/WindowBuffer.bsv` | CPU wrapper; the parts for this buffer are under `#ifdef WB_RECONF` |
| `../sdk/examples/window_poc_reconf.c` | Test inside Piccolo |
| `tb/` | Standalone testbench and checker, planted faults and their log |
| `run.py`, `synth.tcl` | The whole flow |
| `builds/<build>/rtl/` | Verilog of `mkCore` and everything below it, as simulated |
| `builds/<build>/manifest.txt` | SHA-256 of those files |
| `builds/<build>/validation.txt` | Log of the tests |
| `isa_win_off.txt` | Check of the current sources with `ISA_WIN=0`, after the fix in `CPU_Stage2.bsv` |
| `builds/<build>/synthesis.txt`, `reports/` | Synthesis settings and Vivado reports |
