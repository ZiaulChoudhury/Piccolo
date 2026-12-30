# Power and energy estimates of Piccolo with and without the window buffer

All power numbers are Vivado estimates after place and route, not measurements on a board.

## Summary

- **Sobel through the window buffer with scalar drain costs more energy than Sobel in software on the stock core.** Dynamic energy per window rises from 24.3 nJ to 42.4 nJ (+75%). Dynamic power is 88 mW against 66 mW, and the frame takes 31% more cycles.
- **The buffer hardware itself draws 27 mW in that run:** 5 mW in the line buffer, 2 mW in the merge unit and 20 mW in the wrapper.
- **With Vivado's default activity**, the core with the buffer has 64 mW more dynamic power (52 to 116 mW), and 131 mW more at P = 32. This is an overestimate for this workload: recorded activity gives 27 mW for the buffer instead of 72 mW.
- Static power is 2.47 W for the whole VU9P and is the same for every build, so comparisons use dynamic power.

## Setup

| Item | Value |
|---|---|
| Input RTL | `wb_reconf/builds/` at `0cafa7a`, unchanged; all hashes match. `origin/piccolo-wb-reconf` had not moved on. |
| Tool and part | Vivado 2027.1.0, `xcvu9p-flga2104-2L-e`, top `mkCore`, out of context |
| Clock | 10.000 ns (100 MHz), clock source set to `BUFGCTRL_X0Y0` |
| Flow | `synth_design -max_uram 0`, `opt_design`, `place_design`, `phys_opt_design`, `route_design`; same settings for every build |
| `keep_hierarchy` | on `mkWindowBuffer`, `mkLine` and `mkMerge`; none in `stock` |
| Conditions | typical process, 25 °C ambient, 26.4 °C junction, 0.85 V |
| Compiler for the Sobel program | clang and LLD 21.1.8, `-O3` |

**Builds:** `stock` is Piccolo without the buffer. `reconf` has the runtime-reconfigurable buffer with P = 16. `fixed` has the buffer for K = 9 and W = 2048 only, so it takes part in the default-activity estimate but not in the Sobel run.

## Table A. Place and route at 100 MHz

| Build | LUT | FF | BRAM36 | URAM | WNS (ns) | TNS (ns) | WHS (ns) | Timing met |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| stock | 11,969 | 6,638 | 2 | 0 | 0.759 | 0.000 | 0.011 | yes |
| reconf | 18,585 | 21,347 | 6 | 0 | 0.445 | 0.000 | 0.010 | yes |
| fixed | 17,749 | 21,087 | 6 | 0 | 0.322 | 0.000 | 0.010 | yes |

The route reports show no routing errors. In every build they also list one net with explicit gaps, although all routable nets are counted as fully routed. The buffer builds have 4 of their block RAMs in the line buffer.

**Baseline.** The repeated synthesis gives the numbers of `wb_reconf/REPORT.md` again:

| Build | LUT | FF | BRAM36 | WNS (ns) | Same as `wb_reconf` |
|---|---:|---:|---:|---:|---:|
| stock | 11,982 | 6,202 | 2 | 1.484 | yes |
| reconf | 18,509 | 20,911 | 6 | 1.846 | yes |
| fixed | 17,777 | 20,892 | 6 | 1.846 | yes |

## Vectorless power

Vivado's default activity, no simulation.

**Table B, mW**

| Build | Total | Static | Dynamic | Clocks | Signals | Logic | BRAM | DSP | Confidence |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| stock | 2,522 | 2,470 | 52 | 15 | 16 | 17 | 1 | 3 | Medium |
| reconf | 2,587 | 2,471 | 116 | 27 | 43 | 40 | 5 | 2 | Medium |
| fixed | 2,603 | 2,471 | 132 | 28 | 48 | 49 | 5 | 3 | Medium |

**Table C, by part, mW**

| Part | Stock | Reconf | Fixed |
|---|---:|---:|---:|
| Line buffer | – | 5 | 5 |
| Merge unit | – | 2 | 2 |
| Wrapper | – | 65 | 77 |
| Rest of core | 52 | 44 | 48 |
| Total | 52 | 116 | 132 |

| Comparison | Dynamic (mW) | Dynamic (%) | Total (mW) | Total (%) |
|---|---:|---:|---:|---:|
| reconf − stock | +64 | +123.1% | +65 | +2.6% |
| fixed − stock | +80 | +153.8% | +81 | +3.2% |
| reconf − fixed | -16 | -12.1% | -16 | -0.6% |

Two things here come from the assumed activity and should not be read as properties of the hardware:

- `fixed` gets more power than `reconf`, although it is smaller.
- The rest of the core gets less power in the buffer builds than in `stock`, although its logic is the same.

## Activity-based power: one Sobel frame

The routed netlist of each core ran the program inside the Piccolo SoC in xsim. Switching was recorded between two markers around the kernel.

- Frame: 64 × 32 pixels, two sweeps, 1,860 windows. Same kernel function in both programs.
- Both runs give the expected checksum, 4207105645, and exactly the cycle count of the RTL simulation.
- The recorded interval equals the cycle count times 10 ns.

**Table D**

| Run | Total (mW) | Static (mW) | Dynamic (mW) | Confidence | SAIF coverage (%) |
|---|---:|---:|---:|---:|---:|
| stock software | 2,537 | 2,470 | 66 | High | 99.7 |
| reconf window buffer | 2,559 | 2,471 | 88 | High | 99.6 |

| Run | Clocks | Signals | Logic | BRAM | DSP |
|---|---:|---:|---:|---:|---:|
| stock software | 15 | 26 | 21 | 3 | 2 |
| reconf window buffer | 27 | 31 | 21 | 7 | 2 |

**Table E, by part, mW**

| Part | Stock software | Reconf window buffer |
|---|---:|---:|
| Line buffer | – | 5 |
| Merge unit | – | 2 |
| Wrapper | – | 20 |
| Rest of core | 66 | 61 |
| Total | 66 | 88 |

**Table F, energy**

| Run | Cycles | Frame time (µs) | Dynamic energy/frame (nJ) | Dynamic energy/window (pJ) | Total energy/frame (nJ) | Total energy/window (pJ) |
|---|---:|---:|---:|---:|---:|---:|
| stock software | 68,470 | 684.70 | 45,190 | 24,296 | 1,737,084 | 933,916 |
| reconf window buffer | 89,690 | 896.90 | 78,927 | 42,434 | 2,295,167 | 1,233,961 |

**Comparison**

| Quantity | stock software | reconf window buffer | Difference | % |
|---|---:|---:|---:|---:|
| Dynamic power (mW) | 66 | 88 | +22 | +33.3% |
| Cycles per frame | 68,470 | 89,690 | +21,220 | +31.0% |
| Dynamic energy per frame (nJ) | 45,190 | 78,927 | +33,737 | +74.7% |
| Dynamic energy per window (pJ) | 24,296 | 42,434 | +18,138 | +74.7% |
| Total energy per frame (nJ) | 1,737,084 | 2,295,167 | +558,083 | +32.1% |
| Total energy per window (pJ) | 933,916 | 1,233,961 | +300,045 | +32.1% |

Dynamic energy of the window buffer alone: 24,216 nJ per frame, 13,020 pJ per window.

**Where the power goes, mW:**

| Instance | stock software | reconf window buffer |
|---|---:|---:|
| `cpu` | 58 | 83 |
| `cpu/csr_regfile` | 2 | 2 |
| `cpu/gpr_regfile` | 2 | 3 |
| `cpu/gpr_regfile/regfile` | 2 | 2 |
| `cpu/near_mem` | 48 | 47 |
| `cpu/near_mem/dcache` | 6 | 3 |
| `cpu/near_mem/icache` | 42 | 44 |
| `cpu/stage2_mbox` | 3 | 3 |
| `cpu/stage2_wbuf` | – | 27 |
| `cpu/stage2_wbuf/drainQ` | – | 4 |
| `cpu/stage2_wbuf/mx` | – | 2 |
| `cpu/stage2_wbuf/px` | – | 5 |
| `fabric_2x3` | 6 | 3 |
| `near_mem_io` | 2 | 1 |
| `plic` | 1 | – |

- In both runs the instruction cache is the largest consumer, at 42 and 44 mW. The software still executes three `win.get` instructions and the Sobel arithmetic for every window, so this cost remains and lasts 31% longer.
- The data cache and the bus fabric draw less with the buffer (3 mW each instead of 6 mW).
- Power is printed to 1 mW, so the energy values carry an uncertainty of about 1% from rounding alone, and small parts much more.

## Share of the window buffer

| Case | `stage2_wbuf` (mW) | `mkCore` (mW) | Share |
|---|---:|---:|---:|
| Vectorless, reconf | 72 | 116 | 62% |
| Vectorless, fixed | 84 | 132 | 64% |
| Activity-based, reconf | 27 | 88 | 31% |

## Table G. P sweep of the reconfigurable design

Vectorless power, as in Table B. P is fixed when the hardware is built; each row is a separate build. Both new builds passed the runtime-switching test for all four K, the K = 9, W = 2048 frame, the planted fault, and 67 of 67 ISA tests (`builds/reconf_p24/validation.txt`, `builds/reconf_p32/validation.txt`).

| P | LUT | FF | BRAM36 | WNS (ns) | Total (mW) | Dynamic (mW) | Window buffer (mW) | Dynamic minus stock (mW) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 16 | 18,585 | 21,347 | 6 | 0.445 | 2,587 | 116 | 72 | 64 |
| 24 | 19,898 | 26,923 | 6 | 0.553 | 2,613 | 141 | 87 | 89 |
| 32 | 21,310 | 32,759 | 6 | 0.487 | 2,655 | 183 | 135 | 131 |

| Part | P = 16 | P = 24 | P = 32 |
|---|---:|---:|---:|
| Line buffer | 5 | 5 | 6 |
| Merge unit | 2 | 3 | 4 |
| Wrapper | 65 | 79 | 125 |
| Rest of core | 44 | 54 | 48 |
| Total | 116 | 141 | 183 |

From P = 16 to P = 32, dynamic power rises by 67 mW (58%). Almost all of the increase is in the wrapper, which holds a copy of all P windows and feeds them to the drain queue. The line buffer and merge unit together go from 7 to 10 mW, and the number of block RAMs does not change. All three builds meet 100 MHz.

## Limits

- Vivado estimates after place and route, not board measurements.
- Out of context, without I/O power. Static power is that of the whole device.
- One kernel on one small synthetic frame. The data cache is not flushed before the kernel, unlike in the paper's kernel experiments.
- Filling the image, `win.cfg` and packing the strips are outside the measured interval. Packing is extra work that only the window buffer version needs, so its full cost is higher than shown.
- Scalar drain only. A consumer that takes whole windows was not measured.
- The netlist simulation has no gate delays, so glitches are not counted.
- The cycle count of the software version depends on the compiler.
- The split by part follows the design hierarchy, unlike the subtraction used for area in Table 9 of the paper.
- The P sweep uses default activity, which overestimates the buffer for this workload.

## Changes to the scripts of the brief

None of them changes what is measured.

1. `tb.v`: reset is released at 198 ns instead of 202 ns. At 202 ns the top module misses the one clock edge at which it enables the end-of-program watch, and the simulation never ends.
2. `make_sim.py`: module names inside the netlist get the prefix `net_`. The netlist has its own `FIFO2` and `FIFO20`, which replaced the library modules of the SoC around it.
3. `sim.sh`: no `--override_timeunit` and `--override_timeprecision` for the netlist. The Xilinx models are written in ps; with 1 ns units the global reset would last 100 µs.
4. `power_saif.tcl`: `report_switching_activity` needs a list of nets in this version.
5. Added: `sweep.sh` runs the commands of Section 8.2, `collect_results.py` reads the reports.
6. The work was done in a `git worktree` of the existing repository instead of a fresh clone.

## Suggested line for the paper

> Post-route Vivado estimates at 100 MHz, with switching activity from gate-level simulation of a 64×32 Sobel frame, give 88 mW of dynamic power for the core with the window buffer and 66 mW for the original core running the same kernel in software. The line buffer and merge unit account for 7 mW. With scalar drain the frame takes 31% more cycles, so dynamic energy per window rises from 24.3 nJ to 42.4 nJ.
