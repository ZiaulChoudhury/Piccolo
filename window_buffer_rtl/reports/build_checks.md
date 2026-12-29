# Build and synthesis checks

## Verilog builds

IC = 1024, D = 8. PASS means: no `bsc` error or unexpected warning, every register,
FIFO and memory matches the declared inventory, the overlap memory has the listed
size, the pins match, no print statements, and `keep_hierarchy` is on all three
instances. Times are for six builds in parallel.

| Config | Mode | Memory | Window bits | Seconds | Result |
|---:|---:|---:|---:|---:|---:|
| 3_1 | configurable | 16x1024 | 72 | 2 | PASS |
| 3_2 | configurable | 16x1024 | 144 | 2 | PASS |
| 3_8 | configurable | 16x1024 | 576 | 2 | PASS |
| 3_64 | configurable | 16x1024 | 4,608 | 7 | PASS |
| 3_512 | configurable | 16x1024 | 36,864 | 59 | PASS |
| 5_1 | configurable | 32x1024 | 200 | 2 | PASS |
| 5_2 | configurable | 32x1024 | 400 | 2 | PASS |
| 5_8 | configurable | 32x1024 | 1,600 | 3 | PASS |
| 5_64 | configurable | 32x1024 | 12,800 | 14 | PASS |
| 7_1 | configurable | 48x1024 | 392 | 2 | PASS |
| 7_2 | configurable | 48x1024 | 784 | 2 | PASS |
| 7_8 | configurable | 48x1024 | 3,136 | 5 | PASS |
| 7_64 | configurable | 48x1024 | 25,088 | 29 | PASS |
| 9_1 | configurable | 64x1024 | 648 | 3 | PASS |
| 9_2 | configurable | 64x1024 | 1,296 | 3 | PASS |
| 9_8 | configurable | 64x1024 | 5,184 | 6 | PASS |
| 9_8_fixed | fixed | 64x1024 | 5,184 | - | PASS |
| 9_64 | configurable | 64x1024 | 41,472 | 50 | PASS |
| 9_512 | configurable | 64x1024 | 331,776 | 727 | PASS |

## Synthesis (preliminary)

Vivado 2027.1 development build, `xcvu9p-flga2104-2L-e`, out of context, no place and
route. **Values are the `mkCore` instance only**, so the stimulus and reduction logic
of `mkHardware` are excluded. Not finished: 9_512.

| K | P | Mode | LUT | LUTRAM | SRL | FF | RAMB36 | RAMB18 | DSP |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 3 | 1 | configurable | 36 | 0 | 0 | 121 | 0 | 1 | 0 |
| 3 | 2 | configurable | 49 | 0 | 0 | 156 | 0 | 1 | 0 |
| 3 | 8 | configurable | 120 | 0 | 0 | 356 | 0 | 1 | 0 |
| 3 | 64 | configurable | 426 | 0 | 0 | 2,157 | 0 | 1 | 0 |
| 3 | 512 | configurable | 2,693 | 0 | 0 | 16,505 | 0 | 1 | 0 |
| 5 | 1 | configurable | 115 | 0 | 0 | 257 | 1 | 0 | 0 |
| 5 | 2 | configurable | 174 | 0 | 0 | 412 | 1 | 0 | 0 |
| 5 | 8 | configurable | 453 | 0 | 0 | 1,336 | 1 | 0 | 0 |
| 5 | 64 | configurable | 2,812 | 0 | 0 | 9,902 | 1 | 0 | 0 |
| 7 | 1 | configurable | 189 | 0 | 0 | 449 | 1 | 1 | 0 |
| 7 | 2 | configurable | 462 | 0 | 0 | 837 | 1 | 1 | 0 |
| 7 | 8 | configurable | 1,605 | 0 | 0 | 3,120 | 1 | 1 | 0 |
| 7 | 64 | configurable | 11,815 | 0 | 0 | 24,177 | 1 | 1 | 0 |
| 9 | 1 | configurable | 416 | 0 | 0 | 711 | 2 | 0 | 0 |
| 9 | 2 | configurable | 767 | 0 | 0 | 1,344 | 2 | 0 | 0 |
| 9 | 8 | configurable | 3,428 | 0 | 0 | 5,190 | 2 | 0 | 0 |
| 9 | 8 | fixed | 25 | 0 | 0 | 1,249 | 2 | 0 | 0 |
| 9 | 64 | configurable | 26,535 | 0 | 0 | 40,831 | 2 | 0 | 0 |

### Window registers against `P*K*K*D`

| K | P | Mode | mkMerge FF | P*K*K*D | K*(P+K-1)*D | Ratio |
|---:|---:|---:|---:|---:|---:|---:|
| 3 | 1 | configurable | 74 | 72 | 72 | 1.03 |
| 3 | 2 | configurable | 99 | 144 | 96 | 0.69 |
| 3 | 8 | configurable | 245 | 576 | 240 | 0.43 |
| 3 | 64 | configurable | 1,592 | 4,608 | 1,584 | 0.35 |
| 3 | 512 | configurable | 12,350 | 36,864 | 12,336 | 0.34 |
| 5 | 1 | configurable | 205 | 200 | 200 | 1.02 |
| 5 | 2 | configurable | 350 | 400 | 240 | 0.88 |
| 5 | 8 | configurable | 1,222 | 1,600 | 480 | 0.76 |
| 5 | 64 | configurable | 9,334 | 12,800 | 2,720 | 0.73 |
| 7 | 1 | configurable | 397 | 392 | 392 | 1.01 |
| 7 | 2 | configurable | 775 | 784 | 448 | 0.99 |
| 7 | 8 | configurable | 3,006 | 3,136 | 784 | 0.96 |
| 7 | 64 | configurable | 23,587 | 25,088 | 3,920 | 0.94 |
| 9 | 1 | configurable | 656 | 648 | 648 | 1.01 |
| 9 | 2 | configurable | 1,279 | 1,296 | 720 | 0.99 |
| 9 | 8 | configurable | 5,073 | 5,184 | 1,152 | 0.98 |
| 9 | 8 | fixed | 1,157 | 5,184 | 1,152 | 0.22 |
| 9 | 64 | configurable | 40,260 | 41,472 | 5,184 | 0.97 |

Where the ratio is well below 1, only one K is possible, and Vivado has merged
identical registers of overlapping windows. Evidence:

- `mkMerge` then has exactly `K*(P+K-1)*D` flip-flops plus the lane count and the valid
  bit: `3_8` has 240 + 5, `9_8_fixed` has 1,152 + 5.
- In the synthesized netlists of both, output pins of different lanes that show the
  same pixel are driven by one register. Lane 0 element 2, lane 1 element 1 and lane 2
  element 0 are all driven by `win_2_reg`.

With several runtime K values the packing of a lane depends on K, so fewer registers
have the same next value. The effect fades as `K_MAX` grows: see the K=5 rows, which
are partly merged, against the K=7 and K=9 rows. No `dont_touch` is used.

## Structural checks

| Check | Result |
|---|---|
| Missing modules, multiple drivers | none: synthesis read only `files.f`, 0 critical warnings |
| Inferred latches | 0 |
| Combinational loops | 0 |
| Verilator, Yosys | not installed, not run |

## `mkHardware` in xsim

`make smoke`, IC = 16: `3_8`, `9_8`, `7_4`, `5_1` configurable and `9_8` fixed all pass.
No X after the first valid windows, every signature bit that carries lanes toggles, and
eight sweeps give exactly `8*(I_c-K+1)` beats, so the core runs at one beat per cycle.
