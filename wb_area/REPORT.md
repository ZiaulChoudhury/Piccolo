# Window buffer area: report

Vivado 2027.1, part `xcvu9p-flga2104-2L-e`, 200 MHz clock constraint (5.000 ns),
out-of-context synthesis only. No place-and-route and no power analysis.

UltraRAM is switched off (`synth_design ... -max_uram 0`). With the default setting
Vivado put the 64-bit overlap memory of (9,4) in one UltraRAM and used no block RAM,
which cannot be compared with the block RAM of the other entries. (3,4), (5,4) and
(7,4) were synthesized before the setting was added. Repeating them with it gave the
same hierarchical utilization, row by row, and the same WNS.

## Results

LUT, FF and BRAM are the `wb_core` row of the hierarchical report: `mkLine`,
`mkMerge`, and the few LUTs that connect them. The stimulus source and the output
reduction around `wb_core` are not included. No entry uses LUTRAM, SRL or DSP.

<!-- results -->
| K | P | LUT | FF | BRAM36 | mkLine LUT | mkLine FF | mkMerge LUT | mkMerge FF | WNS (ns) | Validated in | Status |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---|
| 3 | 4 | 53 | 201 | 1.0 | 37 | 45 | 13 | 156 | 3.317 | Piccolo | PASS |
| 5 | 4 | 46 | 377 | 2.0 | 30 | 45 | 13 | 332 | 3.113 | standalone test | PASS |
| 7 | 4 | 96 | 618 | 3.0 | 80 | 46 | 13 | 572 | 3.044 | standalone test | PASS |
| 9 | 4 | 53 | 922 | 4.0 | 37 | 46 | 13 | 876 | 3.048 | standalone test | PASS |
| 3 | 16 | 101 | 585 | 1.0 | 85 | 141 | 13 | 444 | 3.266 | standalone test | PASS |
| 5 | 16 | 101 | 953 | 2.0 | 85 | 141 | 13 | 812 | 3.253 | standalone test | PASS |
| 7 | 16 | 103 | 1385 | 3.0 | 87 | 141 | 13 | 1244 | 3.243 | standalone test | PASS |
| 9 | 16 | 103 | 1881 | 4.0 | 87 | 141 | 13 | 1740 | 3.235 | standalone test | PASS |
| 3 | 64 | 297 | 2125 | 1.0 | 281 | 529 | 13 | 1596 | 3.206 | standalone test | PASS |
| 5 | 64 | 296 | 3260 | 2.0 | 280 | 528 | 13 | 2732 | 3.194 | standalone test | PASS |
| 7 | 64 | 298 | 4460 | 3.0 | 282 | 528 | 13 | 3932 | 3.186 | standalone test | PASS |
| 9 | 64 | 304 | 5725 | 4.0 | 288 | 529 | 13 | 5196 | 3.18 | standalone test | PASS |
| 3 | 256 | 1081 | 8281 | 1.0 | 1065 | 2077 | 13 | 6204 | 3.145 | standalone test | PASS |
| 5 | 256 | 1080 | 12488 | 2.0 | 1064 | 2076 | 13 | 10412 | 3.133 | standalone test | PASS |
| 7 | 256 | 1083 | 16760 | 3.0 | 1067 | 2076 | 13 | 14684 | 3.125 | standalone test | PASS |
| 9 | 256 | 1084 | 21097 | 4.0 | 1068 | 2077 | 13 | 19020 | 3.119 | standalone test | PASS |
<!-- end of results -->

WNS is the synthesis estimate for the whole wrapped top, including the stimulus
source and the output reduction. It is not a routed result.

### How to read the numbers

- **`mkMerge` flip-flops.** The source declares P separate windows of K*K*8 bits.
  Neighbouring windows share most of their pixels, so many of those registers
  always hold the same value, and Vivado keeps one copy. K*(P+K-1)*8 bits
  remain, plus an 11-bit column counter and a valid bit. For (3,4): 144 + 12 = 156.
  All 16 entries match K*(P+K-1)*8 + 12 exactly.
- **`mkLine` flip-flops.** The strip register (P*8 bits), the 11-bit column
  counter, the sweep counter (1 or 2 bits) and a valid bit. For (3,4): 32 + 13 = 45.
  At P = 64 and P = 256 there are 3-4 and 15-16 more. In (3,64), where the cells
  were listed, they are copies of the sweep bit that Vivado made for fan-out.
- **BRAM.** The overlap memory is (K-1)*8 bits by 2048 words. It depends on K and
  the width only, not on P.
- **LUT.** From P = 16 up, the total is 4*P plus 37 to 60. The 4*P part is the 2-to-1
  selection between the first emitting sweep, when fewer than K-1 rows are held, and
  later sweeps: P*8 bits, two per LUT. K has almost no effect. `mkMerge` needs 13 LUTs
  in every entry, because cutting out the columns is wiring.
- **P = 4.** (5,4) and (9,4) need no such selection, because K-1 is a multiple of P;
  (5,4) is therefore smaller than (3,4). (7,4) is the largest of the four, at 96 LUTs: it
  selects 64 bits, and the choice depends on a 2-bit sweep counter. How Vivado mapped it
  was not examined further.

For a fixed K, neither LUT nor FF ever falls as P grows, and BRAM does not change with P.

## Cleanup

The two modules, their methods, the data layout and the output order are kept.

| Change | Why |
|---|---|
| Overlap word is (K-1)*8 bits, was 32. Window is K*K*8 bits, was 256. Strip is P*8 bits, was padded to P+K-1 elements. | Sizes follow from K, P and 8 bits. |
| Column counters count to the exact width; for 2048 they have 11 bits. | The old 10-bit fields stop at 1023. The old generator refuses 2048. |
| Overlap FIFO holds exactly W words. Read and write pointers are both the column counter. | The FIFO always holds one word per column, so its pointers and the column counter are the same number. The library FIFO asked for 4096 entries and built 8192. The next word is read ahead, so the FIFO sustains one word per cycle. |
| `inQ` holds one strip, was 32. `shorOut0` (64) and `winQ` (16) are gone. | One entry is enough for one strip per cycle, because it can be refilled in the cycle it is emptied. A finished beat waits in the window registers, which hold while it is not taken. |
| The four 10-stage barrel shifters are gone. | Their amounts were constants. The one offset that is needed is wiring plus a 2-to-1 selection. |
| `q0`, `q1` and `qK` are gone. | They unpacked or copied data. Columns are cut out of the vector by wiring. |
| Performance counters, `pw_active` and the `fl_*` counters are gone. | Not part of the buffer. `drained` comes from the valid bits. |
| `configure` keeps its arguments and stores none of them. | Everything it carried is fixed when the sources are generated. The wrapper is unchanged there, and the old snapshots still build. |
| Only counters and valid bits are reset. | Data registers and the memory do not need it. |
| Fill counts sweeps exactly: one store-only sweep for (5,4) and (7,4), two for (9,4). | The old code gave one or three. |
| (7,4): sweep 1 stores rows 4-7 and emits 2 windows per column. | Rows 0-6 and 1-7 are complete then. The old code had no such sweep. |

### Storage for (3, 4), before and after

Bits declared in the generated Verilog, before synthesis. "Before" is
`gen_lb_snapshot.py --tb fixed` at width 1000, because it cannot generate 2048;
its storage is the same at widths 16 and 1000. The pointers inside the library
queues are not counted.

| Storage | Before | After |
|---|---:|---:|
| Overlap memory | 32 x 8192 = 262,144 | 16 x 2048 = 32,768 |
| Input queue | 32 x 48 = 1,536 | 1 x 32 = 32 |
| `shorOut0` queue | 64 x 48 = 3,072 | 0 |
| `winQ` queue | 16 x 1024 = 16,384 | 0 |
| Barrel shifters | 4 x 549 = 2,196 | 0 |
| Window registers | 4 x 256 = 1,024 | 4 x 72 = 288 |
| Pipeline registers in `mkMerge` | 195 | 0 |
| Counters, control, configuration, FIFO pointers and cache | 651 | 25 |

## Changes to Piccolo

`src_Core/CPU/WindowBuffer.bsv` only:

- The counters behind `win.stat` live there now. Selector 6 counts strips and 7
  counts beats, as before. 11 and 12 are unchanged.
- Selectors 1-5 describe the module interfaces as seen by the wrapper:
  1 and 2 are cycles in which a strip or a vector did or did not cross the `mkLine`
  interface, 3 is cycles in which `mkLine` could not take a strip, 4 and 5 are
  cycles in which a vector or a beat did or did not cross the `mkMerge` interface.
- The number of valid windows in the first emitting sweep comes from the generated
  `FIRST_LANES`. The `window_poc` snapshots do not define it and get the old value.

With this change, `window_poc_drain.c` still passes in Piccolo with the old
snapshots `lb_16x16_k3_p4` and `lb_16x16_k3_p8` (196 of 196 windows each).

`sdk/examples/window_poc_quick.c` is new. The Makefile did not need a change.

## Validation

(3,4) passes inside Piccolo, and the injected fault fails:
`entries/3_4/soc_validation.txt`. The CPU reads windows slowly through `win.get`,
so that run shows correctness and backpressure, not throughput. Throughput is
measured in the standalone test of the same Verilog: one beat per cycle inside a
band and K-1 idle cycles between bands.

On the case of the baseline run (16x16, K=3, P=4, 4 sweeps, 56 beats), measured
from the first strip accepted to the last beat:

| | Total cycles | Before the first beat | Idle after bands 1, 2, 3 | Cycles per beat |
|---|---:|---:|---|---:|
| Original, `--tb baseline` | 268 | | | 4 |
| Original, `--tb fixed` | 90 | 17 | 13, 2, 2 | 1 |
| Cleaned | 66 | 4 | 2, 2, 2 | 1 |

The other entries are validated standalone, as listed in `README.md`.

## Limits

- Only (3,4) was run inside Piccolo.
- For P = 64 and 256 the standalone test compares the first and last 4 beats of each
  output sweep and counts all beats. It does not compare the beats in between.
- The CPU wrapper counts the windows of a beat in 6 bits, so it cannot serve
  P = 64 or 256. This was so before and does not affect the measured modules.
- Nothing in the brief was left undone.
