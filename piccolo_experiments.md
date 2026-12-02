# Piccolo window-buffer experiments

Record of Part II Piccolo work: SoC changes, how `mkLine`/`mkMerge` were interfaced at different **P**, and measured cycle / stall data.

**Related:** [`window_poc/README.md`](window_poc/README.md) (build/run), [`../Window_Buffer_TACO_2027/part2_design.md`](../Window_Buffer_TACO_2027/part2_design.md) (plan).

**Platform:** `builds/RV32ACIMU_Piccolo_verilator` (RV32ACIMU, Verilator).  
**Accel base:** `0xC000_2000` (Piccolo `INCLUDE_ACCEL0` slot).  
**Image (all functional tests):** `image[r][c] = (r+1)*(c+1) % 100` on a **4×4** map, **K=3** → four 3×3 windows.

---

## 1. Experiment catalog

| ID | Name | HW behind accel0 | Host feed | Result | Key numbers |
|----|------|------------------|-----------|--------|-------------|
| E0 | MMIO stub smoke | Behavioral FIFO stub (no LineBuffer) | 1 packed PUT / GET | **PASS** | `ctr=1`, `csum=0x4030201` |
| E1 | Real windows, **P=4** | `lb_4x4_k3_p4` (`mkLine`+`mkMerge`) | 4 strips × height 4 | **PASS** `wins=4` `puts=4` | feed=3307, get=3233; line busy=8 idle=17989 full=0 |
| E2 | Bluesim P=2 schedule | `paper_code` / snapshot P=2, `loop_over=1` | FILL then STEADY, 2 els/PUT | **PASS** (golden windows) | Confirmed before Piccolo port |
| E3 | Real windows, **P=2** | `lb_4x4_k3_p2` | FILL rows 0–1 + STEADY 2–3 | **PASS** `wins=4` `puts=8` | feed=8853, get=13730; line busy=16 idle=29307 full=0 |

Golden window pack order (columns right→left, each top→bottom) — same for E1/E2/E3:

| # | TL (c,r) | 9 pixels |
|---|----------|----------|
| 0 | (0,0) | 3 6 9 · 2 4 6 · 1 2 3 |
| 1 | (1,0) | 6 9 12 · 4 6 8 · 2 3 4 |
| 2 | (0,1) | 4 8 12 · 3 6 9 · 2 4 6 |
| 3 | (1,1) | 8 12 16 · 6 9 12 · 4 6 8 |

---

## 2. Results table (Piccolo accel counters)

Functional runs on Verilator with real `mkLine`+`mkMerge`. Counter reads are MMIO at end of test (`0x28`–`0x4C`). Idle is FU-side (`LIDLE` / `MIDLE`).

| Exp | Input | P | Accel counter reads | FU idle cycles |
|-----|--------|--:|---------------------|----------------|
| E1 | 4×4 image, K=3; **1** width sweep of vertical strips height 4 (4 PUTs, MEMIN=48) | 4 | CTR=4, WCTR=4, LBUSY=8, LIDLE=17989, LFULL=0, LPUTS=4, MBUSY=16, MIDLE=20275, MWINS=2 | line **17989**, merge **20275** |
| E3 | 4×4 image, K=3; **FILL** rows 0–1 then **STEADY** rows 2–3 (8 PUTs × 2 els, MEMIN=32) | 2 | CTR=8, WCTR=4, LBUSY=16, LIDLE=29307, LFULL=0, LPUTS=8, MBUSY=16, MIDLE=31515, MWINS=2 | line **29307**, merge **31515** |

Host `rdcycle` (not accel regs): E1 feed=3307 get=3233; E3 feed=8853 get=13730.

Register key: CTR/WCTR = wrapper puts/windows; L\* = mkLine; M\* = mkMerge; MWINS = dual-get beats (×2 windows each).

---

## 3. Recorded data (detail)

### E0 — Stub (`AXI4_Accel` without LineBuffer)

Purpose: prove `INCLUDE_ACCEL0` SoC wiring + `__win_*` MMIO API before linking real RTL.

```
Window_Accel (POC): map 0xc0002000 .. 0xc0003000
window_poc: cfg / put / get
window_poc: PASS ctr=1 csum=0x4030201
PASS
```

### E1 — P=4 on Piccolo (canonical counter run)

**Build:** `WINDOW_LB=lb_4x4_k3_p4` (default).  
**Software:** `sdk/examples/window_poc.c`.  
**Schedule:** one left→right width sweep; each PUT is a vertical strip of rows `0..3` (P=4, MEMIN=48; LO+HI MMIO writes).

| Metric | Value |
|--------|------:|
| Result | PASS |
| Wrapper puts / windows | 4 / 4 |
| `rdcycle` feed | 3307 |
| `rdcycle` get | 3233 |
| `rdcycle` feed+get | 6540 |
| mkLine busy / idle / full_stall | 8 / 17989 / 0 |
| mkLine put_count | 4 |
| mkMerge busy / idle | 16 / 20275 |
| mkMerge win_count (get_0 beats) | 2 |

Earlier feed-only timing (before perf MMIO, same functional PASS): feed=2265, get=3325, total=5590. Prefer the **counter run** above for Part II attribution.

**Interpretation:** `busy ≪ idle`, `full_stall=0` → FU is waiting on the host MMIO path, not back-pressuring the CPU. Merge `win_count=2` means two dual-window beats (`get_0`+`get_1`); wrapper `WCTR=4` counts individual 3×3s.

### E2 — Bluesim P=2 (pre-Piccolo)

**Config:** IMG=4, K=3, P=2, `px.configure(..., loop_over=1, ...)`.  
**Feed:** FILL rows 0–1 across width, then STEADY rows 2–3; RX=2 elements per `put`.  
**Check:** printed windows match golden table. Required `loop_over=1` because P&lt;K (early-window / `loop_over=0` produced wrong windows).

### E3 — P=2 on Piccolo

**Build:** `WINDOW_LB=lb_4x4_k3_p2`.  
**Software:** `sdk/examples/window_poc_p2.c`.  
**Schedule:** FILL then STEADY as in E2; each PUT packs 2 pixels (MEMIN=32; PUT_LO triggers; PUT_HI ignored OK).

| Metric | Value |
|--------|------:|
| Result | PASS |
| Wrapper puts / windows | 8 / 4 |
| `rdcycle` feed | 8853 |
| `rdcycle` get | 13730 |
| mkLine busy / idle / full_stall | 16 / 29307 / 0 |
| mkLine put_count | 8 |
| mkMerge busy / idle | 16 / 31515 |
| mkMerge win_count (get_0 beats) | 2 |

**Boot log confirms params:** `IMG=4 K=3 P=2 MEMIN=32`.

**vs E1:** twice the PUTs (8 vs 4) and longer host `rdcycle` intervals; FU busy remains tiny vs idle; still `full=0`. Parallelism **P=2** is exercised in the strip width / merge dual outputs, while the MMIO host still dominates wall cycles.

---

## 4. Changes to Piccolo (full detail)

### 4.1 Reused stock SoC hooks (unchanged map)

Piccolo already had an optional accelerator port gated by `-D INCLUDE_ACCEL0`:

| File | Role |
|------|------|
| `src_Testbench/SoC/SoC_Map.bsv` | `accel0` at `0xC000_2000`, size 4K; slave/master/IRQ indices |
| `src_Testbench/SoC/SoC_Fabric.bsv` | Address decode → `accel0_slave_num` |
| `src_Testbench/SoC/SoC_Top.bsv` | Instantiates `mkAXI4_Accel`, connects slave/master, `init` with base/lim |
| `src_Testbench/SoC/AXI4_Accel_IFC.bsv` | Slave + optional master + `init` + `interrupt_req` |

No CPU decode / ISA change yet: Part II Stage 0 uses **fabric MMIO**, keeping the same `__win_*` names planned for later `.insn` FU.

### 4.2 Build flags (`RV32ACIMU_Piccolo_verilator/Makefile`)

```make
WINDOW_LB ?= lb_4x4_k3_p4
CUSTOM_DIRS = $(REPO)/window_poc/$(WINDOW_LB)
BSC_COMPILATION_FLAGS += -D INCLUDE_ACCEL0 -cpp -Xcpp -I$(REPO)/window_poc/$(WINDOW_LB)
```

- **`INCLUDE_ACCEL0`** — compile in accel0.
- **`CUSTOM_DIRS`** — Bluespec finds `linebuffer.bsv`, `merger.bsv`, barrels, `datatypes.bsv`.
- **`-cpp -Xcpp -I…`** — C-preprocess `#include "params.bsvh"` and `#if (REPL < KERNL)` / `#if (MEMIN <= 32)` inside `AXI4_Accel.bsv`.
- Switch config: `make WINDOW_LB=lb_4x4_k3_p2 compile` then rebuild `simulator` (`rm -rf obj_dir exe_HW_sim` when Verilog changes).

**Cpp note:** BSV `'hXX` hex literals break the C preprocessor (`'` starts a char constant). Accel register compares use **decimal** offsets (e.g. `off == 24` for PUT_LO).

### 4.3 `AXI4_Accel.bsv` — window MMIO front-end

Replaced the stock / stub accel with a wrapper that:

1. Instantiates **`mkLine`** and **`mkMerge`**.
2. Auto-configures after soft reset from `params.bsvh` macros (`IMG`, `KERNL`, `REPL`, `REPLPADD`, `MEMIN`).
3. Bridges AXI4 32/64-bit MMIO ↔ strip PUTs and serialized window GETs.
4. Exposes wrapper + FU performance counters.

**Data path**

```
CPU store PUT_LO[/PUT_HI]
    → fa_do_put(strip) → mkLine.put
mkLine.get → mkMerge.put          (rule rl_line_to_merge)
mkMerge.get_0 + get_1             (rule rl_drain_merge)
    → FIFO f_win (+ hold reg for 2nd window)
CPU load GET × 3                  → 9-byte window (72b serialized)
```

**Configure policy (compile-time)**

| Condition | `mkLine.configure` gist |
|-----------|-------------------------|
| `REPL < KERNL` (P=2) | `loop_over=1`, fill uses P&lt;K path (`IMG, 1, 1, REPLPADD-K+1, …`) |
| `REPL >= KERNL` (P=4) | early-window path (`IMG, 0, 0, REPL-K+1, …`) |

`mkMerge.configure(KERNL, KERNL-1, 3, 0, 0, IMG)` in both cases.

**PUT triggering**

| MEMIN | Trigger |
|------:|---------|
| ≤32 (P=2) | Write **PUT_LO** calls `mkLine.put(truncate(lo))`; PUT_HI accepted as OK no-op |
| >32 (P=4) | PUT_LO latches low bytes; write **PUT_HI** forms `{hi[15:0], lo}` and puts |

**GET serialization:** each merge window is 72 bits (9×8); software reads `WIN_GET` three times (low 32, mid 32, high 8). Dual outputs are flattened into `f_win` so the host always pulls one window at a time via `__win_get`.

**CTRL:** bit0 soft-reset (`clean_line`, clear FIFOs/counters, re-run configure); bit1 `clear_perf` only.

### 4.4 Frozen LineBuffer snapshots

Copied from `LineBuffer/paper_code` (via `testbench.sh` sizing), **not** live-edited from Piccolo builds:

| Dir | REPL (P) | MEMIN | REPLPADD | RX | Notes |
|-----|----------|-------|----------|----|-------|
| `window_poc/lb_4x4_k3_p4/` | 4 | 48 | 6 | 4 | P≥K schedule |
| `window_poc/lb_4x4_k3_p2/` | 2 | 32 | 4 | 2 | P&lt;K + `loop_over`; includes `testLine_ref.bsv` |

Both snapshots include **perf methods** mirrored from paper_code: `busy_cycles`, `idle_cycles`, (`full_stall_cycles` on line), `put_count` / `win_count`, `clear_perf`.

### 4.5 LineBuffer paper_code (shared with Piccolo snapshots)

Added on-FU accounting used by E1/E3:

- **`mkLine`:** busy (active work), idle (configured but idle), `full_stall` (inQ full), put/get counts.
- **`mkMerge`:** busy, idle, put_count, win_count (dual-get groups).

These let Piccolo attribute **host-bound idle** vs **FU work** without relying only on `rdcycle` around MMIO loops.

### 4.6 SDK / host API

| Path | Role |
|------|------|
| `sdk/include/window_intrin.h` | `__win_cfg`, `__win_put`, `__win_get`, `__win_clear_perf`, status/perf macros |
| `sdk/examples/window_poc.c` | E1 harness + golden checks + prints |
| `sdk/examples/window_poc_p2.c` | E3 FILL/STEADY harness |

`__win_cfg` today only pulses soft-reset; K/P/W are **fixed by the Verilog build** and read back from CFG_* for sanity. Later: same API → custom `win.*` instructions.

`__win_put(strip, h)` packs up to 6 bytes into LO/HI and always writes both registers (safe for P=2 because HI is ignored).

### 4.7 Evolution of the interface (what changed over time)

1. **Stub accel** — prove map + API (E0).  
2. **Link real `mkLine`/`mkMerge` at P=4** — CUSTOM_DIRS snapshot, configure, LO+HI put, window golden (E1).  
3. **Perf MMIO + paper_code counters** — Part II stall story (E1 numbers above).  
4. **Parameterize wrapper** — `#include params.bsvh`, `#if` on P vs K and MEMIN; second snapshot + E3.  
5. **Still TODO for Part II ISA path:** drop MMIO; keep `__win_*` as `.insn` / FU decode.

---

## 5. How configurations differ

### 5.1 Side-by-side

| | P=4 (E1) | P=2 (E3) |
|--|----------|----------|
| Snapshot | `lb_4x4_k3_p4` | `lb_4x4_k3_p2` |
| Parallelism meaning | Host can feed **4** pixels/strip; merge can emit **2** windows/beat | Host feeds **2** pixels/strip; merge still **2** windows/beat |
| MEMIN / PUT | 48-bit; LO then HI triggers | 32-bit; LO triggers |
| Line configure | `loop_over=0` early path | `loop_over=1` P&lt;K fill |
| Host loops | 1× width (4 puts) | FILL width + STEADY width (8 puts) |
| When windows appear | After enough columns in the single sweep | After STEADY sweep (fill primes the buffer) |
| Software | `window_poc.c` | `window_poc_p2.c` |

### 5.2 Host strip pictures

**P=4 — one sweep**

```
for c in 0..3:
  put [ image[0][c], image[1][c], image[2][c], image[3][c] ]  // (+ pad to MEMIN)
then get four 3×3 windows
```

**P=2 — FILL / STEADY**

```
FILL:   for c in 0..3:  put [ image[0][c], image[1][c] ]
STEADY: for c in 0..3:  put [ image[2][c], image[3][c] ]
then get four 3×3 windows (two per merge beat, serialized on GET)
```

### 5.3 Register map (`0xC0002000`)

| Off | Name | R/W | Meaning |
|-----|------|-----|---------|
| 0x00 | CTRL | W | bit0 soft-reset; bit1 clear_perf |
| 0x04 | STATUS | R | bit0 put_ready; bit1 get_ready |
| 0x08 | CFG_K | R | KERNL from snapshot |
| 0x0C | CFG_P | R | REPL from snapshot |
| 0x10 | CFG_W | R | IMG from snapshot |
| 0x18 | PUT_LO | W | strip bytes 0..3; put if MEMIN≤32 |
| 0x1C | PUT_HI | W | strip bytes 4..; put if MEMIN>32 |
| 0x24 | GET | R | 32-bit chunk of current window |
| 0x28 | CTR | R | wrapper PUT count |
| 0x2C | CSUM | R | debug checksum of PUT words |
| 0x30 | WCTR | R | wrapper window count |
| 0x34 | LBUSY | R | mkLine busy_cycles |
| 0x38 | LIDLE | R | mkLine idle_cycles |
| 0x3C | LFULL | R | mkLine full_stall_cycles |
| 0x40 | MBUSY | R | mkMerge busy_cycles |
| 0x44 | MIDLE | R | mkMerge idle_cycles |
| 0x48 | LPUTS | R | mkLine put_count |
| 0x4C | MWINS | R | mkMerge win_count |

---

## 6. Reproduce

```sh
# --- E1 P=4 ---
cd Piccolo/builds/RV32ACIMU_Piccolo_verilator
make WINDOW_LB=lb_4x4_k3_p4 compile
rm -rf obj_dir exe_HW_sim && make WINDOW_LB=lb_4x4_k3_p4 simulator
cd ../../sdk
./piccolo-clang examples/window_poc.c -o examples/window_poc.elf
./piccolo-run examples/window_poc.elf

# --- E3 P=2 ---
cd ../builds/RV32ACIMU_Piccolo_verilator
make WINDOW_LB=lb_4x4_k3_p2 compile
rm -rf obj_dir exe_HW_sim && make WINDOW_LB=lb_4x4_k3_p2 simulator
cd ../../sdk
./piccolo-clang examples/window_poc_p2.c -o examples/window_poc_p2.elf
./piccolo-run examples/window_poc_p2.elf
```

Expect UART `window_poc[_p2]: PASS` and simulator `PASS`.

---

## 7. Takeaways for Part II

1. Real **`mkLine`+`mkMerge`** run correctly on Piccolo for **P=4** and **P=2** over the same 4×4 / K=3 golden.  
2. Configuration is selected at **Bluespec compile time** via frozen `params.bsvh` snapshots + cpp branches in `AXI4_Accel.bsv`; software only supplies the matching strip schedule.  
3. On this MMIO POC, **idle ≫ busy** and **full_stall=0**: measured time is dominated by the CPU↔AXI feed/get path, which is the utilization story Part II wants before moving the same `__win_*` contract onto a tighter FU / `.insn` path.  
4. Merge `win_count` counts **parallel beats** (2 windows each); wrapper `WCTR` counts **individual** windows — both are consistent with four golden 3×3s.

---

## 8. File index

| Path | Purpose |
|------|---------|
| `src_Testbench/SoC/AXI4_Accel.bsv` | MMIO ↔ mkLine/mkMerge wrapper |
| `builds/RV32ACIMU_Piccolo_verilator/Makefile` | `INCLUDE_ACCEL0`, `WINDOW_LB`, `-cpp` |
| `window_poc/lb_4x4_k3_p4/` | P=4 frozen RTL |
| `window_poc/lb_4x4_k3_p2/` | P=2 frozen RTL |
| `sdk/include/window_intrin.h` | Host API |
| `sdk/examples/window_poc.c` | E1 |
| `sdk/examples/window_poc_p2.c` | E3 |
| `../LineBuffer/paper_code/linebuffer.bsv` | Counters + hybrid line buffer |
| `../LineBuffer/paper_code/merger.bsv` | Counters + merge |

*Last updated: 2026-12-02 — E0/E1/E2/E3 as recorded above.*
