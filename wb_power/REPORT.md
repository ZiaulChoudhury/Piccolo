# Power estimates of Piccolo with and without the window buffer

Interim version: place and route and vectorless power (Steps A and B). The activity-based part follows.

## Table A. Place and route at 100 MHz

| Build | LUT | FF | BRAM36 | URAM | WNS (ns) | TNS (ns) | WHS (ns) | Timing met |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| stock | 11,969 | 6,638 | 2 | 0 | 0.759 | 0.000 | 0.011 | yes |
| reconf | 18,585 | 21,347 | 6 | 0 | 0.445 | 0.000 | 0.010 | yes |
| fixed | 17,749 | 21,087 | 6 | 0 | 0.322 | 0.000 | 0.010 | yes |

## Baseline check, post-synthesis

| Build | LUT | FF | BRAM36 | WNS (ns) | Same as `wb_reconf` |
|---|---:|---:|---:|---:|---:|
| stock | 11,982 | 6,202 | 2 | 1.484 | yes |
| reconf | 18,509 | 20,911 | 6 | 1.846 | yes |
| fixed | 17,777 | 20,892 | 6 | 1.846 | yes |

## Table B. Vectorless power, mW

| Build | Total | Static | Dynamic | Clocks | Signals | Logic | BRAM | DSP | Confidence |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| stock | 2,522 | 2,470 | 52 | 15 | 16 | 17 | 1 | 3 | Medium |
| reconf | 2,587 | 2,471 | 116 | 27 | 43 | 40 | 5 | 2 | Medium |
| fixed | 2,603 | 2,471 | 132 | 28 | 48 | 49 | 5 | 3 | Medium |

## Table C. Vectorless power by part, mW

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

These are Vivado estimates with default activity, out of context, without I/O power.
