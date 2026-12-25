# Window ISA (`win.*`) — Piccolo Near_Mem-class POC

Opcode: RISC-V **custom-0** = `7'b0001011` (`0x0B`). Encoding: **R-type**.

Feed path: **C2_dstart only**. `win.start` is non-blocking: it launches a D$ beat stream on `rg_nb_stream` and retires immediately.

| funct3 | Mnemonic | rs1 | rs2 | rd | Behavior |
|--------|----------|-----|-----|----|----------|
| `000` | `win.cfg` | — | — | x0 | Soft-reset + configure mkLine/mkMerge from `params.bsvh` |
| `010` | `win.get` | — | — | chunk | One 32-bit window chunk; stalls until ready (3× per 9-byte window). Scalar drain only. |
| `011` | `win.stat` | sel | — | value | Perf/status (see below) |
| `101` | `win.start` | base | count | x0 | Stream `count` packed 64-bit beats from D$ (`base + i*8`); returns immediately |

Removed encodings **trap as illegal instruction**: funct3 `001` (`win.put`), `100` (`win.putptr`), `110` (`win.preload`), `111` (`win.lstart`).

## `win.stat` selectors

| sel | Meaning |
|-----|---------|
| 0 | bit0 `put_ready`, bit1 `win.get` ready |
| 1 | mkLine busy cycles |
| 2 | mkLine idle cycles |
| 3 | mkLine full-stall cycles |
| 4 | mkMerge busy cycles |
| 5 | mkMerge idle cycles |
| 6 | line put count (complete strips) |
| 7 | merger beat count (`get_beat`) |
| 8 | `clear_perf` (line+merge counters; does not reset queues) |
| 9 | **unused** — returns 0. Summation is not part of the window buffer. |
| 10 | **bit 0: a window is ready to drain** (scalar: drainQ/serializer; vector: `rg_pend` occupied). bit 1: `win.get` ready. bits [31:8]: `rg_win_count`. |
| 11 | 1 once performance counters are frozen |
| 12 | stream complete: `win.start` D$ stream finished **and** freeze fired |
| 13 | beat XOR of every `mem_rsp` beat (`lo^hi`), cleared at each `win.start` |

Freeze fires when mkLine and mkMerge have finished producing (pipelines drained into `rg_pend`). It does **not** wait for the software/sim consumer to empty the drain queue, so a slow consumer does not inflate busy/idle past end of production.

## Drain modes (`WIN_DRAIN_MODE`)

Build-time selection (default **scalar**). One site in `mkWindowBuffer` (`fn_drain_vector`); later `win.cfg` could drive it.

```sh
make WINDOW_LB=lb_16x16_k3_p8 WIN_DRAIN_MODE=scalar compile simulator
make WINDOW_LB=lb_16x16_k3_p8 WIN_DRAIN_MODE=vector compile simulator
```

| Mode | Consumer | How windows leave the buffer |
|------|----------|------------------------------|
| `scalar` | Piccolo scalar code via `win.get` | Small 16-entry `drainQ` of `OutBits` windows; 32-bit chunks |
| `vector` | Tightly coupled sim FU `mkWinVecConsumer` | Whole beat (all valid windows of `rg_pend`) in one cycle, with accept backpressure |

Both modes use only `win.start`. Windows are produced in paper order (columns right to left, each column top to bottom). A matching sum is not a matching window; golden checks compare pixels.

Vector simulation dumps `vec_windows.bin` (9 bytes/window) and `vec_sums.bin` (little-endian u32, extra check) in the simulator cwd. Plusargs: `+vec_stall_slow`, `+vec_stall_random`.

## Build

From `builds/RV32ACIMU_Piccolo_verilator`:

```sh
make full_clean
make WINDOW_LB=lb_16x16_k3_p8 LPACE=0 WIN_DRAIN_MODE=scalar compile
rm -rf obj_dir exe_HW_sim
make WINDOW_LB=lb_16x16_k3_p8 LPACE=0 WIN_DRAIN_MODE=scalar simulator
```

`LPACE` remains wired into the `win.start` stream rule (E8 snapshots use `LPACE=0`).

P=4 / P=16 snapshots: `python3 window_poc/gen_lb_snapshot.py <IMG> 3 <P>`.

Validation: `window_poc/drain_modes_validate.sh`.

C API: `sdk/include/window_intrin.h` via GNU `.insn r`.

Hardware: `src_Core/CPU/WindowBuffer.bsv` in Stage2 (`-D ISA_WIN`).
