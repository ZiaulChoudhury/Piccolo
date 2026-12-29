# Runtime-reconfigurable window buffer in Piccolo: report

Vivado 2027.1, part `xcvu9p-flga2104-2L-e`, clock constraint 10.000 ns (100 MHz),
out-of-context synthesis of `mkCore` with `-max_uram 0`. No place-and-route and no power
analysis. All ports of `mkCore` stay open.

## Results

<!-- results -->
| Build | Part | LUT | LUTRAM | FF | BRAM36 | BRAM18 | DSP | WNS (ns) |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| Stock | Line buffer | 0 | 0 | 0 | 0 | 0 | 0 |  |
| Stock | Merge unit | 0 | 0 | 0 | 0 | 0 | 0 |  |
| Stock | Wrapper and integration | 0 | 0 | 0 | 0 | 0 | 0 |  |
| Stock | Rest of core | 11,982 | 190 | 6,202 | 2 | 0 | 15 |  |
| Stock | Total | 11,982 | 190 | 6,202 | 2 | 0 | 15 | 1.484 |
| Fixed | Line buffer | 92 | 0 | 141 | 4 | 0 | 0 |  |
| Fixed | Merge unit | 13 | 0 | 1,740 | 0 | 0 | 0 |  |
| Fixed | Wrapper and integration | 5,690 | 372 | 12,809 | 0 | 0 | 0 |  |
| Fixed | Rest of core | 11,982 | 190 | 6,202 | 2 | 0 | 15 |  |
| Fixed | Total | 17,777 | 562 | 20,892 | 6 | 0 | 15 | 1.846 |
| Reconfigurable | Line buffer | 352 | 0 | 142 | 4 | 0 | 0 |  |
| Reconfigurable | Merge unit | 23 | 0 | 1,740 | 0 | 0 | 0 |  |
| Reconfigurable | Wrapper and integration | 6,152 | 372 | 12,827 | 0 | 0 | 0 |  |
| Reconfigurable | Rest of core | 11,982 | 190 | 6,202 | 2 | 0 | 15 |  |
| Reconfigurable | Total | 18,509 | 562 | 20,911 | 6 | 0 | 15 | 1.846 |
<!-- end of results -->

- **Line buffer** and **Merge unit** are the `mkLine` and `mkMerge` rows of the hierarchical
  report.
- **Rest of core** is the stock total in every build.
- **Wrapper and integration** is what remains, so the parts add up to the total. It has two
  terms: `mkWindowBuffer` without `mkLine` and `mkMerge`, and the change in the rest of the core
  against stock.

| Wrapper and integration | LUT | FF |
|---|---:|---:|
| Fixed: wrapper | 5,415 | 12,736 |
| Fixed: rest of the core minus stock | 275 | 73 |
| Reconfigurable: wrapper | 5,877 | 12,754 |
| Reconfigurable: rest of the core minus stock | 275 | 73 |

The second term is not only new logic. Vivado also optimized unchanged modules a little
differently once the buffer was there; for example the CSR file became smaller and the caches
larger. It is the same in both builds.

WNS is an estimate after synthesis, not a routed result. All three builds meet the constraint.

### What runtime K and W cost

| Reconfigurable minus fixed | LUT | FF | BRAM36 |
|---|---:|---:|---:|
| Line buffer | +260 | +1 | 0 |
| Merge unit | +10 | 0 | 0 |
| Wrapper and integration | +462 | +18 | 0 |
| **Total** | **+732** | **+19** | **0** |

- **Line buffer:** the multiplexer that aligns the joined column. The fixed buffer selects between
  two shifts, this one between five.
- **Merge unit:** almost nothing. Both versions hold 24 x 9 elements = 1,728 bits after synthesis,
  and no element is selected by K.
- **Wrapper:** the packer that turns the 9 x 9 lane into a K x K window, and the check of the
  settings.
- **FF:** mostly the K and W registers.
- Outside `mkWindowBuffer`, every row of the hierarchical report is the same in the two builds.

### Most of the wrapper is a copy of the beat

In both builds, 10,368 flip-flops of the wrapper are `rg_pend`: the 16 windows of a beat, copied
out of `mkMerge` while they are sent to the drain queue one by one. That is about half of all
flip-flops in the core. The copied beat has only 1,728 different bits. Vivado did not merge the
equal ones, presumably because `keep_hierarchy` on `mkMerge` hides from it that they are equal.

The brief allows the beat to stay in the grid instead. This was not done, because the fixed build
has to use the existing wrapper and the two would no longer be comparable. The copy is the first
place to look for savings.

## Design

- **Overlap memory:** 64 bits x 2048, four 36 Kb block RAMs, sized for K = 9. The bottom 8 rows of
  each strip are written back whatever K is.
- **Alignment:** one multiplexer on the 24-element joined column. The shift is 8 in the first sweep
  and 9-K later. After it, row 0 of the grid is the top row of lane 0 for every K.
- **Window grid:** 24 rows x 9 columns, shifted by one column per accepted strip. Lane i starts at
  row i. K decides only when the first beat of a sweep is complete.
- **Lane layout:** 81 elements, x*9+y, independent of K. The wrapper packs only the one window that
  is being read.
- **Settings:** one K register and one W register, both in the wrapper. The alignment shift, the
  number of valid windows, K-1 and W-1 are derived from them.
- **`win.cfg`:** funct3 0, K in rs1 and W in rs2. Valid if K is 3, 5, 7 or 9 and
  K+1 <= W <= 2048. Anything else, including x0, x0, starts a new frame and keeps K and W. After
  reset K = 3 and W = 2048.
- No CPU file had to change for the operands. x0 is not treated specially for custom-0; it reads
  as 0, which is invalid.

## Validation

Each core was built with the Piccolo Makefile and tested. The Verilog that was simulated is the
Verilog that was synthesized; `run.py` checks the hashes. The only edit in between is the
`keep_hierarchy` attribute on three instances.

| Test | Stock | Fixed | Reconfigurable |
|---|---|---|---|
| Standard ISA tests (rv32ui, um, ua, uc, mi) | 67 of 67 | 67 of 67 | 67 of 67 |
| One frame, K = 9, W = 2048, in Piccolo | | pass | pass |
| 19 frames with changing K and W, in Piccolo | | | pass |
| The same with one wrong pixel | | | fails, as it must |
| Buffer alone, 25 frames, free-running | | | pass, one beat per cycle |
| Buffer alone, 25 frames, random pauses | | | pass |
| `bsc`: rules that can never fire | none | none | none |

**Inside Piccolo** (`window_poc_reconf.c`), one program runs 19 frames without a reset:

- the reset values, all four K, widths from the smallest (W = K+1) to 2048;
- eight invalid settings: K = 4, W = 4 with K = 7, W = 4096, the old `win.cfg`, W = K, W = 2049, and
  K or W valid only in the low bits. K = 5 and W = 40 stay in force after each of them, and the
  next valid setting is taken.

It checks the exact number of windows, strips and beats, completion, that no window is left over,
and pixels against a reference computed from the image, K and W. All windows are compared in 16
frames. In the other three, and in the K = 9, W = 2048 frame, the first and last 2 beats of each
sweep are compared and the rest are counted.

**Buffer alone**, every window of 25 frames is compared, for each K at five or more widths
including 2048. K and W change between all frames. Some frames stop in the middle of a sweep, so
that the next one depends on `win.cfg` clearing the counters. Inside a band there is one beat per
cycle, and K-1 idle cycles between bands.

**Planted faults:** eight faults that depend on K, W or the switch between frames were put into
copies of the sources. The standalone test catches all of them (`tb/planted_faults.txt`).

## Do the runtime registers survive synthesis?

Yes. `builds/reconf/reports/runtime_registers.txt` lists them from the synthesized netlist:

- **K:** all 4 bits, plus two copies of one bit that Vivado made for fan-out. They drive the
  alignment into the grid, the first beat of a sweep, the number of valid windows and the packer.
- **W:** 11 of 12 bits. They drive both column counters, the overlap memory address, the first-sweep
  flag and the number of valid windows. Bit 11 was removed because nothing depends on it: only W-1
  is used, in 11 bits, and W = 2048 gives 2047 without it.
- None of the remaining bits is driven by a constant. The fixed build has no such registers.

## Differences from the brief

1. **Stock core.** When the three cores were built, the core of this branch did not work with
   `ISA_WIN` off: 45 of the 67 ISA tests passed, and some of the others hung. In commit `ec5b906`,
   `enq` in `CPU_Stage2.bsv` lost the condition that only loads, stores and atomics go to the data
   cache. With `ISA_WIN` on, `enq` is only called for those, so the fault did not show. The brief does
   not allow CPU changes, so the stock build uses the `src_Core` files of the first commit, `7b5a885`,
   which are identical to upstream Piccolo.

   The fault was fixed afterwards, on request, in `CPU_Stage2.bsv`. `make ISA_WIN=0` now passes all 67
   tests. The results above are not affected: stock is still the original core, and the other two
   builds give the same Verilog with the fix, file by file (`isa_win_off.txt`).
2. **Fixed build.** The `WindowBuffer.bsv` of `4e07120` does not compile for K = 9: its 4-bit chunk
   counter cannot count 21 chunks. It now has 5 bits when a window needs them. For smaller windows
   nothing changes: the Verilog for `wb_area/entries/3_4` is the same as before, apart from serial
   numbers in wire names.

## Limits

- The netlist after synthesis was not simulated.
- P is 16 only, as decided in the brief.
- Nothing in the brief was left undone.
