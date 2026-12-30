| P | 16×16 T_4 | 16×16 C_sw | 16×16 S_4 | 128×128 T_4 | 128×128 C_sw | 128×128 S_4 |
|---:|---:|---:|---:|---:|---:|---:|
| 4 | 9,054 | 8,456 | 3.74× | 707,923 | 654,292 | 3.70× |
| 8 | 5,648 | 8,336 | 5.90× | 420,200 | 644,241 | 6.13× |
| 16 | 5,073 | 8,360 | 6.59× | 379,918 | 640,089 | 6.74× |

| IMG | P | T_4 old | T_4 new (unrounded) | Change | S_4 old | S_4 new | Pairs 1/2/3 limited by |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 16 | 4 | 9,066.25 | 9,054.25 | -0.13% | 3.73× | 3.74× | work / work / work |
| 16 | 8 | 5,650.5 | 5,647.5 | -0.05% | 5.90× | 5.90× | pack / work / pack |
| 16 | 16 | 5,115.75 | 5,072.75 | -0.84% | 6.54× | 6.59× | pack / pack / pack |
| 128 | 4 | 707,936 | 707,923 | -0.00% | 3.70× | 3.70× | work / work / work |
| 128 | 8 | 420,200 | 420,200 | +0.00% | 6.13× | 6.13× | pack / pack / pack |
| 128 | 16 | 378,759 | 379,918 | +0.31% | 6.76× | 6.74× | pack / pack / pack |

| IMG | P | C2_dstart old → new | C2_dstart_drain old → new | T_4_meas old → new | S_meas | O_4 new | mkLine busy | mkMerge busy |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 16 | 4 | 814 → 814 | 5,989 → 5,989 | 25,666 → 25,675 | 1.32× | 5,081 | 176 | 242 |
| 16 | 8 | 470 → 470 | 5,643 → 5,643 | 24,848 → 24,847 | 1.34× | 3,241.5 | 80 | 121 |
| 16 | 16 | 456 → 456 | 5,631 → 5,631 | 24,597 → 24,593 | 1.36× | 2,281.75 | 32 | 64 |
| 128 | 4 | 44,126 → 44,111 | 443,144 → 443,133 | 1,944,773 → 1,944,756 | 1.35× | 393,506 | 11,152 | 15,360 |
| 128 | 8 | 23,652 → 23,652 | 436,508 → 436,507 | 1,885,081 → 1,885,081 | 1.37× | 254,972.875 | 6,016 | 7,679 |
| 128 | 16 | 23,504 → 23,504 | 436,395 → 436,395 | 1,866,091 → 1,866,091 | 1.37× | 186,278.4375 | 2,944 | 4,096 |

| Version | C2_dstart | C2_dstart_drain | Scalar drain share |
|---|---:|---:|---:|
| Blocking `win.start`, unfixed (in paper now) | 19,547 | 400,651 | 95.1% |
| Non-blocking `win.start`, unfixed (`26b8400`) | 23,652 | 436,508 | 94.6% |
| Non-blocking `win.start`, fixed | 23,652 | 436,507 | 94.6% |

| Kernel | Mem-Fed vs Scalar `-O3` | WB+VecFU vs Scalar `-O3` | Drain-Only vs Mem-Fed | End-to-End vs Mem-Fed | [Supp.] Mem-Fed vs SW-Opt | [Supp.] WB+VecFU vs SW-Opt |
|---|---:|---:|---:|---:|---:|---:|
| 3×3 Median | 1.74× / 1.74× | 8.55× / 8.47× | 4.91× / 4.87× | 3.26× / 3.24× | 1.75× | 8.61× |
| Census / LBP | 0.98× / 0.98× | 4.83× / 4.78× | 4.91× / 4.87× | 3.26× / 3.24× | 0.98× | 4.82× |
| Erosion | 0.97× / 0.97× | 4.71× / 4.68× | 4.85× / 4.82× | 3.21× / 3.19× | 0.95× | 4.59× |
| Gaussian | 0.54× / 0.54× | 2.50× / 2.46× | 4.65× / 4.58× | 3.17× / 3.13× | 0.54× | 2.49× |
| Sobel | 0.60× / 0.60× | 1.77× / 1.77× | 2.98× / 2.96× | 2.40× / 2.39× | 0.65× | 1.93× |
| Canny NMS | 0.83× / 0.83× | 1.45× / 1.45× | 1.75× / 1.75× | 1.59× / 1.59× | 0.83× | 1.45× |

| Metric | Old (unfixed RTL) | New (fixed RTL) |
|---|---:|---:|
| 16×16 Drain-Only vs Mem-Fed | 1.68×–4.77× | 1.68×–4.77× |
| 16×16 End-to-End vs Mem-Fed | 1.61×–3.23× | 1.61×–3.23× |
| 128×128 scalar drain (`gen_kernels`) vs SW-Naive | 0.58×–0.79× | 0.58×–0.79× |
| 16×16 scalar drain (`gen_kernels`) vs SW-Naive | 0.57×–0.80× | 0.57×–0.80× |
| 128×128 Drain-Only vs Mem-Fed | 1.75×–4.87× | 1.75×–4.91× |
| 128×128 End-to-End vs Mem-Fed (also introduction and conclusion) | 1.59×–3.24× | 1.59×–3.26× |
| 128×128 kernels where Mem-Fed loses to scalar | 5 of 6 | 5 of 6 |
| 128×128 Mem-Fed cyc/win, Median/Census/Erosion/Gaussian | 42.98–44.96 | 42.98–44.96 |
| 128×128 Mem-Fed cyc/win, Canny | 77.75 | 77.75 |
| 128×128 scalar cyc/win, Gaussian | 24.16 | 24.16 |
| 128×128 scalar cyc/win, Median | 76.43 | 76.43 |
| 128×128 WB+VecFU drain cyc/win, 4 fastest | 8.92–9.82 | 8.86–9.66 |
| 128×128 WB+VecFU drain cyc/win, Sobel | 19.00 | 18.93 |
| 128×128 WB+VecFU drain cyc/win, Canny | 44.36 | 44.36 |
| 128×128 WB+VecFU `lbusy` | 6,016 | 4,084–4,106 |
| 128×128 WB+VecFU `mbusy` | 8,192 | 2,105–2,122 |
| 128×128 WB+VecFU `lfull` (backpressured cycles) | 127,463–651,441 | 127,354–651,328 |
| 128×128 packing cycles, and share of end-to-end on the 4 fastest | ~72k, ~33% | 72,075–72,144, 32.0–33.9% |
