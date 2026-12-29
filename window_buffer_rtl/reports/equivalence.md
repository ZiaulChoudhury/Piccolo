# Functional tests

## Against the original core

The unmodified `window_poc` core (`--tb fixed`) and the cleaned core run on the same
images. Every valid lane of every beat is compared directly, and so are the number of
beats and of windows. All cases match. Cycle counts use the definitions of
`window_poc/tb_line_merge_ii`: II is measured only inside a band, `T_refill` is the idle
time between bands.

| Case | Core | T_total | T_active | T_warmup | T_refill | T_other | II_min | II_max | refill_first |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| K=3 P=8 16x16 | original | 58 | 28 | 17 | 13 | 0 | 1 | 1 | 13 |
| K=3 P=8 16x16 | cleaned | 34 | 28 | 4 | 2 | 0 | 1 | 1 | 2 |
| K=3 P=8 32x32 | original | 154 | 120 | 17 | 17 | 0 | 1 | 1 | 13 |
| K=3 P=8 32x32 | cleaned | 130 | 120 | 4 | 6 | 0 | 1 | 1 | 2 |
| K=5 P=8 16x16 | original | 58 | 24 | 19 | 15 | 0 | 1 | 1 | 15 |
| K=5 P=8 16x16 | cleaned | 34 | 24 | 6 | 4 | 0 | 1 | 1 | 4 |
| K=5 P=8 32x32 | original | 154 | 112 | 19 | 23 | 0 | 1 | 1 | 15 |
| K=5 P=8 32x32 | cleaned | 130 | 112 | 6 | 12 | 0 | 1 | 1 | 4 |
| K=3 P=2 16x16 | original | 154 | 98 | 44 | 12 | 0 | 1 | 1 | 2 |
| K=3 P=2 16x16 | cleaned | 130 | 98 | 20 | 12 | 0 | 1 | 1 | 2 |
| K=3 P=2 32x32 | original | 538 | 450 | 60 | 28 | 0 | 1 | 1 | 2 |
| K=3 P=2 32x32 | cleaned | 514 | 450 | 36 | 28 | 0 | 1 | 1 | 2 |
| K=5 P=4 16x16 | original | 90 | 36 | 46 | 8 | 0 | 1 | 1 | 4 |
| K=5 P=4 16x16 | cleaned | 66 | 36 | 22 | 8 | 0 | 1 | 1 | 4 |
| K=5 P=4 32x32 | original | 282 | 196 | 62 | 24 | 0 | 1 | 1 | 4 |
| K=5 P=4 32x32 | cleaned | 258 | 196 | 38 | 24 | 0 | 1 | 1 | 4 |

Startup is shorter because the 10-stage shifters are gone. The gap between bands is
`K-1` cycles, which is the column fill and cannot be shorter in this architecture.

## All tests

`make test`. The checker derives beats, lanes, masks and data from image geometry, not
from the RTL formula. It requires the exact number of beats and windows, the exact mask
on every beat, stable outputs during stalls, II = 1 inside every band without stalls,
and a band gap of at most `K-1`. The self-test confirms that it rejects a missing, extra
or swapped beat, a wrong mask bit in either direction, and one wrong data bit.

- **matrix**: width 32, partial last bands, random stalls on both sides, several frames
  back to back, minimum width, and a switch to a smaller K, P and I_c.
- **reconfigure**: every runtime K and P in random order on one instance, with widths from
  `K+1`, heights from `K`, and random stalls.
- **fixed**: constant K, P and I_c.
- **full depth**: `I_c = 1024`, two bands, so the last address is written and read back.

| Test | Frames | Result |
|---|---:|---|
| original K=3 P=8 16x16 | 1 | PASS |
| original K=3 P=8 32x32 | 1 | PASS |
| original K=5 P=8 16x16 | 1 | PASS |
| original K=5 P=8 32x32 | 1 | PASS |
| original K=3 P=2 16x16 | 1 | PASS |
| original K=3 P=2 32x32 | 1 | PASS |
| original K=5 P=4 16x16 | 1 | PASS |
| original K=5 P=4 32x32 | 1 | PASS |
| matrix K=3 P=1 | 4 | PASS |
| matrix K=3 P=2 | 4 | PASS |
| matrix K=3 P=4 | 4 | PASS |
| matrix K=3 P=8 | 4 | PASS |
| matrix K=3 P=16 | 4 | PASS |
| matrix K=5 P=1 | 5 | PASS |
| matrix K=5 P=2 | 5 | PASS |
| matrix K=5 P=4 | 5 | PASS |
| matrix K=5 P=8 | 5 | PASS |
| matrix K=5 P=16 | 5 | PASS |
| matrix K=7 P=1 | 5 | PASS |
| matrix K=7 P=2 | 5 | PASS |
| matrix K=7 P=4 | 5 | PASS |
| matrix K=7 P=8 | 5 | PASS |
| matrix K=7 P=16 | 5 | PASS |
| matrix K=9 P=1 | 5 | PASS |
| matrix K=9 P=2 | 5 | PASS |
| matrix K=9 P=4 | 5 | PASS |
| matrix K=9 P=8 | 5 | PASS |
| matrix K=9 P=16 | 5 | PASS |
| reconfigure K_MAX=9 P_MAX=8 | 64 | PASS |
| reconfigure K_MAX=9 P_MAX=16 | 80 | PASS |
| reconfigure K_MAX=7 P_MAX=4 | 36 | PASS |
| reconfigure K_MAX=5 P_MAX=2 | 16 | PASS |
| fixed K=3 P=8 | 2 | PASS |
| fixed K=9 P=8 | 2 | PASS |
| fixed K=7 P=4 | 2 | PASS |
| fixed K=9 P=1 | 2 | PASS |
| full depth K=3 P=4 W=1024 | 1 | PASS |
| checker self-test |  | PASS |
