# Piccolo window-buffer experiments

Record of Part II Piccolo work: SoC changes, how `mkLine`/`mkMerge` were interfaced at different **P**, and measured cycle / stall data.

**Versioning:** experiment IDs name **hardware / feed strategies** (E1…E8). Image size and **P** are separate columns (e.g. E7 on 16×16 P=8 was previously labeled “E7b”; E8 on the same input is “E8a”). Do not treat `a`/`b` suffixes as distinct RTL versions.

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
| E4a | **ISA_WIN** pack-in-loop | Stage2 `WindowBuffer` + `win.*` | gather/pack each strip inside timed feed | **PASS** | feed=3100 get=1124; line idle=4457 merge idle=4549 |
| E4b | **ISA_WIN** preprocessed strips | same FU / insns | offline `strips[]={lo,hi}`; timed loop only `__win_put_words` | **PASS** | feed=**446** get=1110; line idle=**1768** merge idle=**1860** |
| E4c | **ISA_WIN** unrolled `.insn` feed | same FU / insns | preprocess + 4× `win.put` in one asm block (1 `nop` between) | **PASS** | feed=**279**; **after_feed** line idle=**486** merge idle=**551** |
| E5a | **ISA_WIN** `win.putptr` | same + Stage2→D$ bridge | 4× pointer puts (FU loads `{lo,hi}` per strip) | **PASS** | feed=**159**; after_feed line idle=**341** merge idle=**381** |
| E5b | **ISA_WIN** `win.start` | same D$ bridge | one descriptor: base+count; autonomous strip stream | **PASS** | feed=**96**; after_feed line idle=**211** merge idle=**228** (2 D$ beats/strip) |
| E5b′ | **ISA_WIN** `win.start` 1×D$/strip | same; `word64` carries lo\|hi | one 8B-aligned load per strip | **PASS** | feed=**84**; after_feed line idle=**199** merge idle=**216** |
| E5c | **ISA_WIN** `win.start` overlap | depth-2 strip buf; put∥next fetch | same host as E5b′; FSM overlaps D$ with put | **PASS** | feed=**80**; after_feed line idle=**195** merge idle=**212** |
| E6 | **ISA_WIN** 16×16 **P=8** | `lb_16x16_k3_p8` (MEMIN=80) | 2×16 strips via `win.start`; NWIN=196 | **PASS** (golden) | paced start; REPL1/REPL2 drain; `f3_LD` 64b strips |
| E7a | **ISA_WIN** private SRAM 4×4 | `WindowBuffer` RegFile + bypass `inQ` | `preload` (untimed D$) → `clear` → timed `lstart` | **PASS** | FU **N=7** (busy=4 idle=3); eff=**14.2%**; host feed rdcycle=135 |
| E7 | **ISA_WIN** private SRAM (paced) | E7 + `rg_lpace = SHIFT+2` between strip puts | same as E7 row hosts; 16×16 needs pace for golden | **PASS** | `make LPACE=12` on same E8 RTL; 16×16 **`window_poc_e8.c` N≈439** (see E8 contrast) |
| E8 | **ISA_WIN** stall-safe pipes + unpaced `lstart` | E7 feed + redesigned shifters/merge; `LPACE=0`; scaled strip SRAM | `preload` (whole image) → `lstart`; host `window_poc_e8.c` | **PASS** (16×16 + 128×128) | 16×16 FU **N=248**; 128×128 **N=17 916** vs paced **26 647** (see §3 E8) |
| C4-nb | **ISA_WIN** non-blocking `win.start` | E8 + `rg_nb_stream`; sel 12/13; CPU-first D$ arb | C4 ping-pong: pack next frame while FU fetches | **PASS** (gates 1–5; 32-seq stress) | start_occ **13–14**; 16×16 T_4_proj **6734** S_4 **4.95×**; 128 T_4_proj **504 513** S_4 **5.11×** |

Golden window pack order (columns right→left, each top→bottom) — same for E1/E2/E3:

| # | TL (c,r) | 9 pixels |
|---|----------|----------|
| 0 | (0,0) | 3 6 9 · 2 4 6 · 1 2 3 |
| 1 | (1,0) | 6 9 12 · 4 6 8 · 2 3 4 |
| 2 | (0,1) | 4 8 12 · 3 6 9 · 2 4 6 |
| 3 | (1,1) | 8 12 16 · 6 9 12 · 4 6 8 |

---

## 2. Results table (counters + idle)

Functional runs on Verilator with real `mkLine`+`mkMerge`. MMIO exps read `0x28`–`0x4C`; ISA_WIN exps read via `win.stat` (sel 1–7) immediately after timed feed+get (no UART in that window). Busy is always 8/16 for P=4 four-strip runs.

| Exp | Input / host strategy | P | Counter reads | FU idle |
|-----|----------------------|--:|---------------|---------|
| E1 | MMIO; pack+PUT in loop | 4 | LBUSY=8 LIDLE=17989 LFULL=0 LPUTS=4 MBUSY=16 MIDLE=20275 MWINS=2 | line **17989**, merge **20275** |
| E3 | MMIO; FILL+STEADY P=2 | 2 | LBUSY=16 LIDLE=29307 LFULL=0 LPUTS=8 MBUSY=16 MIDLE=31515 MWINS=2 | line **29307**, merge **31515** |
| E4a | `win.*`; gather/pack **inside** timed feed | 4 | LBUSY=8 LIDLE=4457 LFULL=0 LPUTS=4 MBUSY=16 MIDLE=4549 MWINS=2 | line **4457**, merge **4549** |
| E4b | `win.*`; **preprocessed** `strips[c]={lo,hi}`; timed loop = puts only | 4 | LBUSY=8 LIDLE=1768 LFULL=0 LPUTS=4 MBUSY=16 MIDLE=1860 MWINS=2 | line **1768**, merge **1860** |
| E4c | `win.*`; unrolled 4× `.insn` `win.put` (+1 `nop`); **after_feed** snap | 4 | LBUSY=8 LIDLE=**486** LFULL=0 LPUTS=4 MBUSY=16 MIDLE=**551** | line **486**, merge **551** |
| E5a | `win.putptr` ×4 via D$; after_feed snap | 4 | LBUSY=8 LIDLE=**341** LPUTS=4 MIDLE=**381** | line **341**, merge **381** |
| E5b | `win.start(base,4)` autonomous D$ stream; after_feed snap | 4 | LBUSY=8 LIDLE=**211** LPUTS=4 MIDLE=**228** | line **211**, merge **228** |
| E5c | `win.start` + depth-2 overlap (put ∥ prefetch) | 4 | LBUSY=8 LIDLE=**195** LPUTS=4 MIDLE=**212** | line **195**, merge **212** |
| E7a | `preload`+`lstart`; counters start at `lstart` | 4 | LBUSY=**4** LIDLE=**3** N=**7** LPUTS=4 | FU **N=7**; eff **14.2%** |
| E7 | `preload`+`lstart` 16×16 P=8 **paced** | 8 | LBUSY=**80** LIDLE=**359** N=**439** LPUTS=32 | `window_poc_e8.c`; golden PASS |
| E8 | `preload`+`lstart` 16×16 P=8 **unpaced** | 8 | LBUSY=**80** LIDLE=**168** N=**248** LPUTS=32 | same host; golden 196 sums+pixels |

† **E7 “N=68 / idle=1”** was an early unpaced 16×16 run **before** the SHIFT+2 pacing fix; windows were wrong. Use **E7 paced** or **E8** for reported 16×16 numbers.

**Efficiency:** \(M=\) windows over slice, \(N=\) line busy+idle (frozen after feed drain), \(\mathrm{eff\%}=(M/N)/P\times 100\).

| Comparison | feed `rdcycle` | line idle / FU N | merge idle | eff% |
|------------|---------------:|-----------------:|-----------:|-----:|
| E1 MMIO | 3307 | 17989 | 20275 | — |
| E4a pack-in-loop | 3100 | 4457 | 4549 | — |
| E4b preprocessed loop | 446 | 1768 | 1860 | — |
| E4c unrolled asm | 279 | 486 | 551 | — |
| E5a putptr (D$) | 159 | 341 | 381 | — |
| E5b start (2 D$/strip) | 96 | 211 | 228 | — |
| E5b′ start (1 D$/strip) | 84 | 199 | 216 | — |
| **E5c start + overlap** | **80** | **195** | **212** | ~0.5%† |
| **E6 16×16 D$ `start`** | **408** | **494** | **644** | ~5% |
| **E7a `lstart` 4×4** | 135‡ | **N=7** (idle 3) | — | **14.2%** |
| **E7 `lstart` 16×16 paced** | 517‡ | **N=439** (idle 359) | merge N=439 | ~5.6%† |
| **E8 `lstart` 16×16** | 145‡ | **N=248** (idle 168) | merge N=248 | **~9.9%**† |
| E5c vs E5b′ | 84→80 | 199→**195** | ~1 cycle/strip (put∥rsp) | — |
| E7a vs E5c (FU N) | — | 195→**7** (~**28×**) | — | ~0.5→**14%** |
| E7 paced vs E8 (16×16 N) | — | 439→**248** (~**1.8×**) | — | ~5.6→**~9.9%** |
| E6 vs E8 (16×16; E6=D$) | 408→145‡ | ~494→**248** (lstart) | — | D$ `start` still slower |

† Approximate with \(N\approx\) after_feed idle+busy before counter freeze.  
‡ Host `rdcycle` around `lstart` still includes CPU/I$ overhead; **FU N** is the efficiency denominator (counters restart at `lstart` entry).

Register key: L\* = mkLine; M\* = mkMerge; MWINS = dual-get beats (×2 windows each).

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

### E4 — ISA_WIN Near_Mem-class (`win.*` + `WindowBuffer`)

**Build:** `-D ISA_WIN`, `WINDOW_LB=lb_4x4_k3_p4`.  
**Hardware:** [`src_Core/CPU/WindowBuffer.bsv`](src_Core/CPU/WindowBuffer.bsv) in Stage2; encoding [`window_poc/window_isa.md`](window_poc/window_isa.md).  
**Software:** [`sdk/examples/window_poc.c`](sdk/examples/window_poc.c) + [`sdk/include/window_intrin.h`](sdk/include/window_intrin.h) (`.insn`, no MMIO).

#### Strategy E4a — pack inside the timed feed

Each timed iteration: gather column pixels → pack `lo`/`hi` → `__win_put`. FU waits on that C work between puts.

| Metric | Value |
|--------|------:|
| Result | PASS |
| `rdcycle` feed / get | 3100 / 1124 |
| mkLine busy / idle / full / puts | 8 / 4457 / 0 / 4 |
| mkMerge busy / idle / wins | 16 / 4549 / 2 |

#### Strategy E4b — preprocessed strip list

**Idea:** move gather/pack **out** of the timed path so the host only streams ready strips.

```
image → preprocess_strips() → strips[NSTRIP] = { lo, hi }
timed feed:  for c in 0..NSTRIP-1:  __win_put_words(strips[c].lo, strips[c].hi)
timed get:   for n in 0..NWIN-1:    __win_get(...)
then win.stat sel 1..7  (counters before any UART)
```

- `preprocess_strips()` builds `packed_strip_t strips[IMG]` from the 4×4 image (P=4 bytes → `lo`, pad in `hi`).
- Timed feed uses **`__win_put_words`** only (one `win.put` insn per strip; no pack in the loop).
- Same golden 3×3 checks on a second cfg/feed/get pass.

| Metric | Value |
|--------|------:|
| Result | PASS |
| `rdcycle` feed / get | **446** / 1110 |
| mkLine busy / idle / full / puts | 8 / **1768** / 0 / 4 |
| mkMerge busy / idle / wins | 16 / **1860** / 2 |

**Idle improvement (E4b):** vs E1 MMIO ~10× lower; vs E4a pack-in-loop ~2.5× lower. Busy unchanged (same 4 puts / 2 merge beats). Remaining idle is still CPU loop + multi-beat `win.get` gaps, not AXI.

#### Strategy E4c — unrolled pure-`.insn` feed

**Idea:** eliminate the C put loop entirely — four `win.put` in one asm block — and snap counters **immediately after feed** for minimum FU idle.

```
image → preprocess_strips() → strips[] = { lo, hi }
load l0,h0 … l3,h3 into regs
timed feed:
  .insn win.put x0, l0, h0
  nop
  .insn win.put x0, l1, h1
  nop
  .insn win.put x0, l2, h2
  nop
  .insn win.put x0, l3, h3
then win.stat after_feed  (sel 1–6) before any get/UART
golden: __win_get + check (not part of idle snap)
```

| Metric | Value |
|--------|------:|
| Result | PASS |
| `rdcycle` feed | **279** |
| **after_feed** mkLine busy / idle / puts | 8 / **486** / 4 |
| **after_feed** mkMerge busy / idle | 16 / **551** |

**Notes**

- Pure back-to-back puts (no `nop`) **corrupt windows**: sticky `WIN_DONE` valid can retire the next `win.put` before `rl_put` runs. One `nop` between puts is the tightest correct host schedule today.
- A one-shot `valid`→`IDLE` handshake hung Stage2; sticky `WIN_DONE` (MBox-style) restored.
- Busy still 8/16 — same FU work; idle drop is host schedule only.
- **Idle improvement (E4c):** vs E4b ~3.6× lower line idle (1768→486); vs E1 ~37× lower.

#### Strategy E5 — D$ strip fetch (`win.putptr` vs `win.start`)

**Idea:** stop shipping strip data through GPRs. Preprocessed `strips[]` lives in memory; the FU loads via the Near_Mem **D$** (Stage2 `win_mem_tick` inside `rl_pipe`).

| Mode | Insn | Host | after_feed line idle |
|------|------|------|---------------------:|
| E5a | `win.putptr` ×4 (+nop) | one addr per strip | **341** |
| E5b | `win.start(base,4)` | one descriptor | **211** |

**Pick: E5b `win.start`** (lower FU idle and feed `rdcycle`). Busy still 8 — same four puts; idle drop is host/memory scheduling.

**HW notes:** `funct3=4/5` in `WindowBuffer`; Stage2 bridges `CACHE_LD` onto `dmem` while a WIN op is in flight. Stage2-local mem rules lose to `rl_pipe` on `dcache.req` — service must run via `stage2.win_mem_tick` from `rl_pipe`.

#### Strategy E5c — overlap D$ fetch with put

**Idea:** replace serial `MEM_REQ → PUT_WAIT → next` with a **depth-2 strip buffer**: D$ responses enqueue; `mkLine.put` dequeues when `put_ready`. Same-cycle rsp+put when ready; prefetch next beat while a strip sits in the buf.

| | feed | line idle | merge idle |
|--|-----:|----------:|-----------:|
| E5b′ (serial) | 84 | 199 | 216 |
| **E5c (overlap)** | **80** | **195** | **212** |

**Notes:** ~1 cycle/strip saved (put no longer waits a state turn). Same-cycle **D$ re-issue** on rsp hung Near_Mem — left as one-outstanding + arm. Busy still 8.

**Outstanding loads:** Piccolo `MMU_Cache` D$ is **strictly 1-outstanding** (single `req` → wait `valid`). True multi-MSHR strip fetches need Near_Mem changes. E5c’s depth-2 buf is the client-side stand-in (hold strip N while D$ fills N+1). Dropping arm corrupted windows (stale `valid`); credit/`mem_issue` experiments hung. **E7** sidesteps timed D$ with a private strip SRAM (below).

#### Strategy E7 — private strip SRAM (`win.preload` / `win.lstart`)

**Idea:** move DRAM→D$ out of the **timed** efficiency window. Local strip SRAM in `WindowBuffer` (64 entries on early PoCs; **2^SRAM_AW** entries per snapshot in **E8**, sized to hold the full preload for that image):

1. **`win.preload(base,count)`** (funct3=`110`) — D$ sideband fills SRAM (no `mkLine.put`).
2. **`win.lstart(count)`** (funct3=`111`) — put strips from SRAM when `put_ready`; **`mem_req_valid` false**.
3. Perf counters **restart at `lstart` entry** and **freeze** after last put drains (so SW/UART gaps are excluded from **N**).

**Line intake:** `mkSizedFIFOF` `inQ` enq/deq conflict capped throughput ~0.5/cy; switched to **`mkSizedBypassFIFOF`** + `inQ.clear` on `clean_line`; deeper `f_win`. Trace shows **`lstart` puts on consecutive cycles** (no `put_ready` stalls for 4×4).

| | Host feed | FU N (busy+idle) | idle | eff% \((M/N)/P\times100\) |
|--|----------:|-----------------:|-----:|--------------------------:|
| E5c D$ `start` 4×4 | 80 | ~203 | 195 | ~0.5% |
| **E7a `lstart` 4×4** | 135‡ | **7** | **3** | **14.2%** |
| E6 D$ `start` 16×16 | 408 | ~482–494 | ~412–494 | ~5% |
| **E7 `lstart` 16×16 paced** | 517‡ | **439** | **359** | ~**5.6%** |
| **E8 `lstart` 16×16** | 145‡ | **248** | **168** | ~**9.9%** |

**Hosts:** `sdk/examples/window_poc_trace.c` (4×4), `sdk/examples/window_poc_16_p8.c` (16×16; prints `dstart` baseline then paced `lstart`), `sdk/examples/window_poc_e8.c` (**E8** full-image `preload`+`lstart`).  
**ISA:** [`window_poc/window_isa.md`](window_poc/window_isa.md).  
**Note:** 16×16 golden **PASS** after REPL1/REPL2 drain, `f3_LD` 64b strip loads, merge `winQ` beat FIFO, and put pacing ≥ `SHIFT+2` (**E7**). **E8** removes that pacing by fixing the root cause (below).

#### Strategy E8 — stall-safe pipelines, unpaced `lstart` (same feed as E7)

**Problem (E7):** `mkBarrelR` / `mkBarrelL` and the merge front-end used **separate token FIFOs** (`p0…`) while **data lived in registers**. The pipeline advanced every cycle, but valid tokens only moved on handshake. If `mkLine` or `mkMerge` stalled for one cycle, tokens and data **desynchronized** and windows corrupted. The workaround in **E7** was **`rg_lpace = SHIFT+2`**: wait 12 cycles between strip puts so nothing stalls mid-pipe. That restores golden correctness but leaves **`mkLine` mostly idle** on 16×16 (~359 of 439 FU cycles on a paced `window_poc_e8.c` run).

**E8 approach (hardware, not a new feed):**

1. **Barrel shifters** (`window_poc/lb_*/barrelr.bsv`, `barrell.bsv`): each stage is a **`mkPipelineFIFOF` of the full strip vector**; shift happens when the FIFO advances. Data and “valid” stay bundled, so back-to-back puts are safe.
2. **Merge intake** (`merger.bsv` in 16×16 / 128×128 snapshots and `gen_lb_snapshot.py`): replace `_L0/_L1/_L3` + token FIFOs with **`q0 → q1 → qK` data FIFOs** (same stall-safe idea).
3. **`LPACE`**: default **`0`** in `params.bsvh` for snapshots that use the new merge (unpaced `lstart` / `dstart`). Override at build time: `make LPACE=12` reproduces **E7** pacing on the same RTL shell.
4. **Full-image SRAM (large maps):** `SRAM_AW` in `params.bsvh` is generated so private strip SRAM holds **all** preload beats (e.g. 128×128 P=8 → **2048** × 64b entries). Same host flow as 16×16: untimed `win.preload` then timed `win.lstart` — not band-wise `win.start`.
5. **Measurement:** counters **freeze only when both `mkLine.drained` and `mkMerge.drained`** (and `rg_pend_n==0`). `mkLine.drained` uses **in/out counters per internal path** (not `FIFO.notEmpty` reads that blocked load rules). Host polls **`win.stat` sel 11** (`__win_wait_frozen`) before reading busy/idle. Report **execution cycles = busy + idle** separately for line and merge.

**Hosts / build**

| Label | Input | `WINDOW_LB` | Host |
|-------|-------|-------------|------|
| **E8a** | 16×16, K=3, P=8 | `lb_16x16_k3_p8` | `sdk/examples/window_poc_e8.c` `-DWIN_IMG=16` |
| **E8b** | 128×128, K=3, P=8 | `lb_128x128_k3_p8` | same with `-DWIN_IMG=128` |

**Benefits observed (16×16 P=8, same `preload`+`lstart` feed, golden PASS on all 196 windows — sums + pixels):**

| | **E7 (paced)** | **E8 (unpaced)** | Change |
|--|----------------|------------------|--------|
| `mkLine` busy | 80 | 80 | same strip work |
| `mkLine` idle | 359 | **168** | **~2.1× less idle** |
| `mkLine` exec (busy+idle) | 439 | **248** | **~1.8× fewer FU cycles** |
| `mkMerge` busy / idle | 128 / 311 | 128 / **120** | same merge work; less tail idle |
| eff \((M/N)/P\) | ~5.6% | **~9.9%** | unpaced feed; still post-drain idle until freeze |

**128×128 (E8b, `window_poc_e8.c`, golden 15 876 sums, `LPACE=0`, `SRAM_AW=11` → 16 KB strip SRAM):**

| | **E7 paced (`LPACE=12`)** | **E8 unpaced** |
|--|---------------------------|----------------|
| host `lstart` `rdcycle` | 26 727 | **7 846** |
| `mkLine` busy / idle / **N** | 6016 / 20 631 / **26 647** | 6016 / **11 900** / **17 916** |
| `mkMerge` busy / idle / **N** | 8192 / 18 455 / **26 647** | 8192 / **9 724** / **17 916** |
| eff \((M/N)/P\) | ~7.4% | **~11.1%** |

**Remaining bottleneck (E8b):** even unpaced, **~11k line + ~10k merge idle cycles** remain (mostly pipeline drain / merge `pw_active` gaps while `winQ` and `rl_flush_pend` finish). Removing **E7** pacing recovered **~8.7k FU cycles** and **~3.3× faster** host `lstart`, but eff is still ≪100% because **N** counts until `mkLine.drained ∧ mkMerge.drained ∧ rg_pend_n==0`, not window issue rate alone. **D$ `win.start`** on 128×128 remains ~90%+ idle regardless of E8.

**Key files (E8, uncommitted on `main` past `65084f8`):** `WindowBuffer.bsv` (`LPACE`, `SRAM_AW`, freeze/drained), `window_poc_e8.c`, `gen_lb_snapshot.py`, shared `barrel*.bsv` + `linebuffer.bsv` + `merger.bsv` in each `lb_*` snapshot.

#### Roofline C1 / C2 / C_sw — 16×16 only (E8 @ 934c130)

**Scope:** `sdk/examples/window_poc_roofline.c`, `WINDOW_LB=lb_16x16_k3_p8`, `LPACE=0`, K=3, P=8, NBEATS=32, NWIN=196. One ELF per mode (`-DMODE_*`), fresh `piccolo-run` each time. Timing is CPU `rdcycle` (`t1−t0`) with **no UART in the timed region**. Cold-D$ (primary): 64 KiB volatile scrub immediately before `t0`. Warm-L1: `-DWARM_CACHE=1` (skip scrub; `fill_image` / `preprocess_beats` still run first). Golden **PASS** on all 16×16 ELFs (sums for C2\*; checksum/out for C_sw). **128×128** is in the following subsection (verified 2026-12-22, UART `IMG=128`).

| Mode | Timed region |
|------|----------------|
| **C1** | two 32-bit loads per `beats[i]` into a `volatile` sink (no FU) |
| **C1_img** | stream `image[16][16]` into a sink (sanity vs beat layout) |
| **C2_dstart** | `win.cfg` (+ `__win_clear_perf`) before timing; `t0` → `win.start` → `__win_wait_frozen` → `t1` |
| **C2_dstart_drain** | same + pop all 196 sums inside `[t0,t1]` |
| **C2_oracle** | `cfg`+`preload` outside timing; `t0` → `lstart` → freeze → `t1` |
| **C2_oracle_drain** | same + drain 196 sums inside timing |
| **C2_sram** | after flush: `preload`+`lstart`+freeze inside timing |
| **C_sw** | `-O2` 3×3 sliding-window sums over `image` (paper window order) |
| **C_PREP** | cold scrub; `t0` → `preprocess_beats()` from **raw** `image[][]` (no untimed pack) → `t1`; XOR `beats[]` **after** `t1` so `-O2` cannot DCE the stores. No `win.*` |

**Host `rdcycle` (all golden PASS):**

| cache | C1 | C1_img | C2_dstart | C2_dstart_drain | C2_oracle | C2_oracle_drain | C2_sram | C_sw |
|-------|---:|-------:|----------:|----------------:|----------:|----------------:|--------:|-----:|
| **cold D$** | 1324 | 4244 | **407** | 5188 | **290** | 5069 | 621 | **8336** |
| **warm L1** | 1344 | 4035 | **356** | 5138 | **265** | 5047 | 570 | **8508** |

**Derived (16×16, from host `rdcycle`):**

| | cold | warm |
|--|-----:|-----:|
| C1 / C2_dstart | 325% | 378% |
| (C2_dstart − C1) / C1 | −0.69 | −0.74 |
| C_sw / C2_dstart | **20.5×** | **23.9×** |
| C_sw / C2_oracle | **28.7×** | **32.1×** |

**FU counters (after freeze, diagnostic; not the roofline denominator):**

| run | mkLine busy/idle | mkMerge busy/idle |
|-----|-----------------:|------------------:|
| C2_dstart cold | 80 / 58067 | 128 / 58019 |
| C2_dstart warm | 80 / 265 | 128 / 217 |
| C2_oracle cold/warm | 80 / 168 | 128 / 120 |

C1 **>** C2_dstart on this 32-beat map because the host load loop is instruction-bound while `win.start` streams in hardware. Drain variants add ~4.7–5k cycles of host `win.stat` pops (apples-to-apples with C_sw producing 196 sums). Cold C2_dstart `mkLine` idle (~58k) includes software time until freeze is polled; use **host `rdcycle`** for C1/C2/C_sw comparisons. Harness: [`sdk/examples/window_poc_roofline.c`](sdk/examples/window_poc_roofline.c), [`window_poc/roofline_run.sh`](window_poc/roofline_run.sh).

#### Roofline C1 / C2 / C_sw — 128×128 (E8, `full_clean` `lb_128x128_k3_p8`)

**Host:** `window_poc_roofline.c` `-DWIN_IMG=128`, NBEATS=2048, NWIN=15 876, `LPACE=0`. UART **`IMG=128 K=3 P=8`**. All 16 ELFs **golden PASS** (2026-12-22 17:42–17:47 IST). Earlier hang was 16×16 RTL without `full_clean` — discarded.

**Host `rdcycle`:**

| cache | C1 | C1_img | C2_dstart | C2_dstart_drain | C2_oracle | C2_oracle_drain | C2_sram | C_sw |
|-------|---:|-------:|----------:|----------------:|----------:|----------------:|--------:|-----:|
| **cold D$** | 52 789 | 161 897 | **19 547** | 400 651 | **17 934** | 383 185 | 37 408 | **644 241** |
| **warm L1** | 52 789 | 162 828 | **19 520** | 384 756 | **17 951** | 383 181 | 37 391 | **644 307** |

**Derived (128×128):**

| | cold | warm |
|--|-----:|-----:|
| C1 / C2_dstart | 270% | 270% |
| (C2_dstart − C1) / C1 | −0.63 | −0.63 |
| C_sw / C2_dstart | **33.0×** | **33.0×** |
| C_sw / C2_oracle | **35.9×** | **35.9×** |

**FU counters (after freeze):**

| run | mkLine busy/idle | mkMerge busy/idle |
|-----|-----------------:|------------------:|
| C2_dstart cold | 6016 / 71 279 | 8192 / 69 103 |
| C2_dstart warm | 6016 / 13 496 | 8192 / 11 320 |
| C2_oracle cold/warm | 6016 / 11 900 | 8192 / 9 724 |

Drain is ~95% of `*_drain` time (host `win.stat` × 15 876). C2_oracle matches E8b FU **N=17 916**. C1 still **>** C2_dstart (packed-beat SW loop vs HW `win.start`). Log: [`window_poc/roofline_128_live.log`](window_poc/roofline_128_live.log).

#### C_PREP — pack `image` → `beats[]` (cold only, E8 @ 637a5b4 + local harness)

**Mode:** `-DMODE_C_PREP`. Untimed `preprocess_beats()` in `main` is skipped; timed body is cold 64 KiB scrub, then `rdcycle` / pack / `rdcycle`. No window-buffer CSRs. `-O2` stores survive: `run_timed` issues `lbu`/`slli`/`or`/`sw` into `.bss` `beats` **between** the two `rdcycle`s (16×16: `beats` 0x100 B / 32 entries; 128×128: 0x4000 B / 2048 entries). Post-`t1` volatile XOR of every beat.

**Cold host `rdcycle`:**

| IMG | NBEATS | **C_PREP** | `-O2` packing estimate (dynamic insns) |
|-----|-------:|-----------:|----------------------------------------:|
| 16×16 | 32 | **1204** | ~812 |
| 128×128 | 2048 | **76 170** | ~53 385 |

Measured / estimate ≈ **1.48×** (16×16) and **1.43×** (128×128): extra CPI + cold D$ on `image[]` after the 64 KiB scrub.

**Vs coupling stack** (cold; stack \(=\) C1 + C2_dstart + (C2_dstart_drain − C2_dstart)/8):

| IMG | stack | C_PREP / stack | C_PREP as % of stack | stack + C_PREP | C_sw | (stack+C_PREP) / C_sw |
|-----|------:|---------------:|---------------------:|---------------:|-----:|----------------------:|
| 16×16 | 2 328.625 | **0.517** | **51.7%** | 3 532.625 | 8 336 | 42.4% |
| 128×128 | 119 974 | **0.635** | **63.5%** | 196 144 | 644 241 | 30.4% |

C1 16×16 re-run on the same `-O2` binary still **1324** (unchanged). No warm C_PREP.

#### C4 ping-pong — four frames, two buffers (cold only, E8, **blocking** `win.start`)

**Mode:** `-DMODE_C4_PINGPONG`. `beats1[]` / `beats2[]` (same packing as `beats[]`); frames 1 and 3 use `beats1`, 2 and 4 use `beats2`; same `image[][]` for all four frames. Cold 64 KiB D$ scrub, `-O2`, `LPACE=0`, K=3, P=8. Setup before `t0`: `win.cfg` + `__win_clear_perf`. Timed: pack frame 1; for frames 1–3 issue `win.start`, pack the next frame instead of spinning on freeze, then wait frozen and drain; frame 4 start / freeze / drain only. `t1` after the last sum of frame 4. Between frames a `win.cfg` is required (`win.start` does not reset `rg_init_cols` / mkLine). Isolated cold C_PREP / C2_dstart / C2_dstart_drain / C_sw re-runs on the same harness still match the logged values. All four frames **golden=PASS** (196 / 15 876 sums); packing frame *n*+1 did not change frame *n* sums (`mism=0`).

**T_4_meas includes the full scalar drain. T_4_proj and the theoretical T_4 use drain/8, which assumes an unmeasured 8-wide consumer.**

Theory (logged cold; F_n = C2_dstart + drain/8):
T_4 = P_1 + max(F_1,P_2) + max(F_2,P_3) + max(F_3,P_4) + F_4;
O_4 = min(F_1,P_2) + min(F_2,P_3) + min(F_3,P_4);
S_4 = 4 × C_sw / T_4.

| IMG | P | C2_dstart | drain | drain/8 | F | T_4 | O_4 | C_sw | 4×C_sw | S_4 |
|-----|--:|----------:|------:|--------:|--:|----:|----:|-----:|-------:|----:|
| 16×16 | 1 204 | 407 | 4 781 | 597.625 | 1 004.625 | 5 820.625 | 3 013.875 | 8 336 | 33 344 | **5.73×** |
| 128×128 | 76 170 | 19 547 | 381 104 | 47 638 | 67 185 | 371 865 | 201 555 | 644 241 | 2 576 964 | **6.93×** |

**Isolated cold confirm (same `-O2` / D$ scrub / `full_clean` RTL as C4):**

| Mode | 16×16 | 128×128 |
|------|------:|--------:|
| C_PREP / C_PREP_B1 / C_PREP_B2 | 1 204 / 1 204 / 1 204 | 76 170 / 76 170 / 76 170 |
| C2_dstart / B1 / B2 | 407 / 395 / 395 | 19 547 / 19 547 / 19 547 |
| C2_dstart_drain | 5 188 | 400 651 |
| C_sw | 8 336 | 644 241 |

**Wall (full scalar drain):**

| IMG | T_4_meas | 4×C_sw | S_4_meas = 4×C_sw / T_4_meas |
|-----|---------:|-------:|-----------------------------:|
| 16×16 | **22 044** | 33 344 | **1.51×** |
| 128×128 | **1 661 641** | 2 576 964 | **1.55×** |

**Per-frame (cold).** `win.start` occupies Stage2 until the last strip put, so the D$ stream cannot run while packing. `frozen_at_ret=0` on every frame; freeze was observed only after the next-frame pack (`wait_after_pack` 40 / 16 / 16). Isolated C2_dstart implies a freeze tail of ~50–60 cycles, so most of the pack ran **after** the FU was already done. `pack_while_fu` below is “pack finished before freeze was *observed*,” not overlap with a busy FU.

16×16:

| frame | P | stream | FU (issue→freeze obs.) | drain | n | pack_next | wait_after | pack_while_obs |
|------:|--:|-------:|-----------------------:|------:|--:|----------:|-----------:|---------------:|
| 1 | 1 295 | 350 | 1 321 | 3 984 | 196 | 931 | 40 | 931 |
| 2 | 931 | 327 | 1 293 | 3 939 | 196 | 950 | 16 | 950 |
| 3 | 950 | 111 | 1 031 | 3 939 | 196 | 904 | 16 | 904 |
| 4 | 904 | 135 | 264 | 4 839 | 196 | — | — | — |

128×128 (UART `IMG=128 K=3 P=8`):

| frame | P | stream | FU | drain | n | pack_next | wait_after | pack_while_obs |
|------:|--:|-------:|---:|------:|--:|----------:|-----------:|---------------:|
| 1 | 74 293 | 19 541 | 93 833 | 317 629 | 15 876 | 74 252 | 40 | 74 252 |
| 2 | 74 252 | 19 488 | 93 733 | 317 585 | 15 876 | 74 229 | 16 | 74 229 |
| 3 | 74 229 | 19 488 | 93 733 | 317 585 | 15 876 | 74 229 | 16 | 74 229 |
| 4 | 74 229 | 19 498 | 19 554 | 333 525 | 15 876 | — | — | — |

Frame 4 FU (19 554) matches isolated C2_dstart (19 547). Frames 1–3 FU ≈ stream + pack + 16–40.

**Specified projection** from C4 components: drain_n = scalar drain of frame *n*, F_n_proj = FU_n + drain_n/8, then T_4_proj / O_4_proj as above, S_4_proj = 4 × C_sw / T_4_proj (measured C_sw).

| IMG | T_4_proj | O_4_proj | S_4_proj | vs theory T_4 | vs theory O_4 | vs theory S_4 |
|-----|---------:|---------:|---------:|--------------:|--------------:|--------------:|
| 16×16 | 7 291.625 | 2 785 | **4.57×** | +1 471 (**+25.3%**) | −229 (**−7.6%**) | −1.16× |
| 128×128 | 535 936.5 | 222 710 | **4.81×** | +164 072 (**+44.1%**) | +21 155 (**+10.5%**) | −2.12× |

The T_4_proj gap is the delayed freeze poll: measured FU folds pack into issue→freeze observed (16×16: 1 031–1 321 vs C2_dstart **407**; 128×128: ~93.8k vs **19 547**). Using isolated C2_dstart as FU_n instead: T_4 ≈ **5 092** (16×16, −12.5% vs theory) and **358 241** (128×128, **−3.7%** vs 371 865), S_4 ≈ 6.55× / 7.19×. Remaining 128×128 difference vs theory is C4 pack ~74.2k vs C_PREP 76 170 and C4 drain ~318k vs isolated 381 104 (I$ warmer after packing).

**This software-only C4 could not overlap pack with fetch:** Stage2 held WIN until `wbuf.valid`, and `valid` stayed in `WIN_DONE` until the last strip put. Re-run with non-blocking `win.start` is the next subsection.

#### C4 ping-pong — non-blocking `win.start` (cold, E8 RTL, 2026-12-23)

**RTL** (`WindowBuffer.bsv`, `CPU_Stage2.bsv`, `CPU.bsv`). `win.start` launches the D$ stream (`rg_nb_stream`) and retires; other `win.*` stay blocking except `win.cfg` (always one stall cycle in `WIN_CFG_STALL`). `fa_win_mem_tick` stays inside CPU `rl_pipe` (not a Stage2 rule — those lose `dcache.req` to `rl_pipe`). One-cycle D$ arm kept. **Arbitration:** CPU LD/ST/AMO stall while `rg_win_mem_issued`; FU resumes after; ALU `enq_no_dmem` runs in parallel with the tick so packing overlaps the stream. No lost/duplicated beats (Gate 4 XOR). `wbuf.req` is delayed one cycle (`rg_issue_win`) and Stage2 stays BUSY until `rg_win_req_sent && wbuf.valid`, so leftover `WIN_DONE` valid cannot retire the next `win.stat`. Start while a stream is in flight enters `WIN_START_STALL`. Completion poll: **sel 12** (`rg_perf_frozen && !rg_nb_stream`). Beat XOR: **sel 13**.

**Software** (`-DMODE_C4_PINGPONG` / `-DMODE_C4_STRESS`): `beats1`/`beats2` ping-pong; cold 64 KiB scrub; pack while FU fetches; sample sel 12 during pack; FU time is issue→first sel 12 (does not include pack after complete); drain after freeze; `win.cfg` only after drain. Stress: **32** sequences × 4 frames. Five hard gates — any fail means the experiment fails and T_4 is not reported:

1. Do not pack a buffer with an outstanding fetch (`g_fetch_out`).
2. Start-while-busy stalls (`WIN_START_STALL`).
3. Golden sums + isolation (later pack does not change earlier frames) + stress XOR/torn-beat checks.
4. FU beat XOR (sel 13) = CPU checksum of that buffer.
5. After clear, event counters 0; after freeze, puts=`NBEATS` and `rg_win_count` (sel 10≫8) = `NWIN`.

**Isolated cold confirm** (same `-O2` / D$ scrub / `full_clean` RTL as this C4). Logged blocking-start numbers in parentheses:

| Mode | 16×16 | 128×128 |
|------|------:|--------:|
| C_PREP | **1204** (1204) | **76 170** (76 170) |
| C2_dstart | **470** (407) | **23 652** (19 547) |
| C2_dstart_drain | **5643** (5188) | **436 508** (400 651) |
| C_sw | **8336** (8336) | **644 241** (644 241) |

C_PREP and C_sw match the logged values. C2 is higher because start returns immediately and the timed wait includes `WIN_START_STALL` + delayed `req` + STAT_SNAP.

**Wall (full scalar drain)** and **projection** (F_n = FU_n + drain_n/8; T_4 / O_4 / S_4 as above). Theory row is still the blocking-start logged cold table (T_4 = 5 820.625 / 371 865, S_4 = 5.73× / 6.93×).

| IMG | T_4_meas | S_4_meas | T_4_proj | O_4_proj | S_4_proj | vs theory T_4 | vs theory O_4 | vs theory S_4 |
|-----|---------:|---------:|---------:|---------:|---------:|--------------:|--------------:|--------------:|
| 16×16 | **25 290** | 1.32× | **6734.125** | 2944.375 | **4.95×** | +913 (**+15.7%**) | −70 (**−2.3%**) | −0.78× |
| 128×128 | **1 850 128** | 1.39× | **504 513** | 231 654.5 | **5.11×** | +132 648 (**+35.7%**) | +30 100 (**+14.9%**) | −1.82× |

**Per-frame (cold).** `start_occ` is issue→retire of `win.start`. `pack_while_fu` is pack time while the stream is still in flight (sel 12 not yet 1). `wait_after_pack=0` on every overlapping frame: freeze was observed **during** pack, not after.

16×16 (`IMG=16 K=3 P=8`, NBEATS=32, NWIN=196, Gate1 checks=4):

| frame | P | start_occ | FU (issue→sel 12) | drain | drain/8 | n | frozen_at_ret | pack_next | wait_after | pack_while_fu | pack_after_frz |
|------:|--:|----------:|------------------:|------:|--------:|--:|--------------:|----------:|-----------:|--------------:|---------------:|
| 1 | 1 413 | **13** | 497 | 4 233 | 529.125 | 196 | 0 | 1 690 | 0 | 484 | 1 206 |
| 2 | 1 690 | **13** | 558 | 4 137 | 517.125 | 196 | 0 | 1 549 | 0 | 545 | 1 004 |
| 3 | 1 549 | **13** | 326 | 4 137 | 517.125 | 196 | 0 | 1 282 | 0 | 313 | 969 |
| 4 | 1 282 | **13** | 283 | 4 137 | 517.125 | 196 | 0 | — | — | — | — |

128×128 (UART `IMG=128 K=3 P=8`, NBEATS=2048, NWIN=15 876, Gate1 checks=4):

| frame | P | start_occ | FU | drain | drain/8 | n | frozen_at_ret | pack_next | wait_after | pack_while_fu | pack_after_frz |
|------:|--:|----------:|---:|------:|--------:|--:|--------------:|----------:|-----------:|--------------:|---------------:|
| 1 | 72 249 | **38** | 37 479 | 317 612 | 39 701.5 | 15 876 | 0 | 123 456 | 0 | 37 441 | 86 015 |
| 2 | 123 456 | **14** | 37 544 | 317 544 | 39 693 | 15 876 | 0 | 123 473 | 0 | 37 530 | 85 943 |
| 3 | 123 473 | **14** | 37 544 | 317 544 | 39 693 | 15 876 | 0 | 123 473 | 0 | 37 530 | 85 943 |
| 4 | 123 473 | **14** | 22 169 | 317 544 | 39 693 | 15 876 | 0 | — | — | — | — |

All four frames **golden=PASS**; isolate `mism=0`; fu_xor = cpu_xor. Stress **32** sequences (128 frames) both sizes: `GATE3: mismatches=0`, golden **PASS**.

**Vs blocking C4:** start occupancy was the whole stream; now **13–14 cycles** (38 on the first cold 128 frame). `pack_while_fu` ≈ FU time — the D$ stream really runs during pack. T_4_proj is still above theory because pack and FU share the 1-outstanding D$: overlapped 128×128 pack is ~123k vs isolated C_PREP **76 170**. Frame-4 FU (22 169) is close to isolated C2_dstart (23 652) once pack no longer contends.

The first non-blocking wall (25 290 / 1 850 128) was **worse** than blocking (22 044 / 1 661 641) because verification `win.stat` and per-beat sel-12 polls sat inside `t0..t1`. Lean timed re-run is the next subsection (software only, same RTL).

#### C4 ping-pong — lean timed wall (no RTL change, 2026-12-23)

**Why:** non-blocking wall with full scalar drain was 25 290 (16×16) and 1 850 128 (128×128) vs blocking 22 044 / 1 661 641. Two software costs were inside that wall: (1) Gate 5 clears + six `win.stat` reads + `beats_checksum` / XOR before drain; (2) `sample_complete()` sel 12 **once per beat** in the overlapped pack (32 / 2 048 polls).

**Software only** (`sdk/examples/window_poc_roofline.c`). No RTL change (still `ec5b906` FU). Two ELFs:

- **`MODE_C4_PINGPONG` (wall):** `t0..t1` is cold scrub + 4 packs + 4 `win.start` + one sel-12 wait **after** the next pack + 4 scalar drains + `win.cfg` between frames. No sel-12 in the pack loop, no counter clear/read, no checksum, no XOR, no Gate-1 `rdcycle`. Gate 1 is a single `g_fetch_out[]` flag.
- **`MODE_C4_INSTR` (not the wall):** still samples sel 12 during pack so FU = launch → first complete, not launch → post-pack poll. Gates 4–5 run here. T_4_proj uses **INSTR FU** + **timed drain/8**.

Cold D$ only, `-O2`, K=3 P=8 `LPACE=0`, fresh `piccolo-run`. Isolated C2_dstart on this RTL still **470** / **23 652** (blocking 407 / 19 547). C_sw 8 336 / 644 241. **drain/8 assumes an unmeasured 8-wide consumer; wall includes the full scalar drain.**

**Gates:** 1 PASS (flag), 2 PASS (`WIN_START_STALL`), 3 PASS on the timed ELF (196 / 15 876 sums, isolate `mism=0`). 4 and 5 PASS on `C4_INSTR` (XOR + puts=`NBEATS` / `rg_win_count`=`NWIN`). Stress stays the 32-seq result above (not mixed into the wall).

**Wall (full scalar drain).** S_meas = 4×C_sw / T_4_meas.

| IMG | this timed | prev non-blocking | blocking | S_meas |
|-----|----------:|------------------:|---------:|-------:|
| 16×16 | **24 848** | 25 290 | 22 044 | **1.34×** |
| 128×128 | **1 885 081** | 1 850 128 | 1 661 641 | **1.37×** |

16×16 wall dropped **442** cycles. 128×128 wall is **higher**: pack got cheaper, drain got longer (~381k vs ~318k).

**Overlapped pack** (per-beat sel-12 removed):

| IMG | prev pack_next | this pack_next | gone |
|-----|---------------:|---------------:|-----:|
| 16×16 | ~1 300–1 700 (1 690 / 1 549 / 1 282) | **1 237 / 1 145 / 931** | ~350–450 |
| 128×128 | ~123 500 | **92 044 / 92 004 / 92 000** | **~31.4k** |

**Per-frame.** P, `start_occ`, drain from the timed ELF; FU from `C4_INSTR`; drain/8 is an estimate.

16×16:

| frame | P | start_occ | FU_instr | drain | drain/8 |
|------:|--:|----------:|---------:|------:|--------:|
| 1 | 1 399 | 35 | 585 | 4 764 | 595.5 |
| 2 | 1 237 | 12 | 553 | 4 768 | 596 |
| 3 | 1 145 | 12 | 323 | 4 720 | 590 |
| 4 | 931 | 12 | 283 | 5 212 | 651.5 |

128×128:

| frame | P | start_occ | FU_instr | drain | drain/8 |
|------:|--:|----------:|---------:|------:|--------:|
| 1 | 76 329 | 13 | 37 512 | 381 139 | 47 642.375 |
| 2 | 92 044 | 13 | 37 273 | 381 090 | 47 636.25 |
| 3 | 92 004 | 13 | 37 273 | 381 090 | 47 636.25 |
| 4 | 92 000 | 38 | 22 165 | 365 264 | 45 658 |

**T_4 / O_4 / S_4** with F_n = FU_instr + drain_timed/8. Theory is still the blocking-start logged table.

| IMG | T_4 | O_4 | S_4 | theory T_4 / O_4 / S_4 | prev nb T_4 / S_4 |
|-----|----:|----:|----:|------------------------:|------------------:|
| 16×16 | **5 650.5** | 3 238.5 | **5.90×** | 5 820.625 / 3 013.875 / 5.73× | 6 734.125 / 4.95× |
| 128×128 | **420 200** | 254 972.875 | **6.13×** | 371 865 / 201 555 / 6.93× | 504 513 / 5.11× |

16×16 T_4 is **−2.9%** vs theory (timed pack now near C_PREP 1 204). 128×128 T_4 is still **+13.0%**: overlapped pack (~92k) remains above C_PREP 76 170 from D$ sharing.

#### C4 lean P-sweep — P=4 and P=16 (2026-12-23)

Started from **`5eb40b6`** (`5eb40b6224e9735057ef3a180ac8995fb2b40db1`), the lean four-frame P=8 commit. Same K=3, N=4, non-blocking `win.start`, lean `MODE_C4_PINGPONG` / `MODE_C4_INSTR`, `LPACE=0`, cold D$ only, fresh sim per ELF. P=8 snapshots were not edited. T_4 / O_4 / S_4 use **drain/P**. drain/P is an estimate that assumes an unmeasured P-wide consumer. The measured wall still includes the full scalar drain.

Follow-up the same day: `C4_STRESS` now samples sel 12 during pack (same as INSTR); P=16 shift amount is `{rg_strip_n, 6'b0}` so the two-beat join type-checks. Datapath of the join is unchanged.

**Snapshots** (`window_poc/gen_lb_snapshot.py`; generator warns `(IMG-(K-1))%P ≠ 0` on all four):

| snapshot | intended IMG / K / P / MEMIN | UART cfg (simulator) |
|----------|------------------------------|----------------------|
| `lb_16x16_k3_p4` | 16 / 3 / 4 / 48 | **IMG=16 K=3 P=4 MEMIN=48** |
| `lb_128x128_k3_p4` | 128 / 3 / 4 / 48 | **IMG=128 K=3 P=4 MEMIN=48** |
| `lb_16x16_k3_p16` | 16 / 3 / 16 / 144 | **IMG=16 K=3 P=16 MEMIN=144** |
| `lb_128x128_k3_p16` | 128 / 3 / 16 / 144 | **IMG=128 K=3 P=16 MEMIN=144** |

NBEATS = (IMG/P)·IMG·STRIP_BEATS: P=4 → **64** / **4096**; P=16 (`STRIP_BEATS=2`) → **32** / **2048**. NWIN = **196** / **15 876**. ELFs: `piccolo-clang -O2 window_poc_roofline.c -DWIN_IMG=… -DWIN_P=…`.

##### P=16 — Gate 5 ignored; T_4 reported

First compile died on `T0051: Literal 64 is not a valid Bit#(4)`. Shift amount is `{ rg_strip_n, 6'b0 }` (still ×64). Gate 5 was **ignored** so INSTR/stress could finish: `rg_put_count` is joined strips (16 / 1024), software `NBEATS` is D$ beats (32 / 2048). Wins = NWIN on every frame.

| gate | 16×16 | 128×128 |
|------|-------|---------|
| 1–4 | **PASS** | **PASS** |
| 5 | **IGN** (puts 16 vs 32; 1024 vs 2048) | **IGN** |
| 32-seq stress | **PASS** `seqs=32 frames=128 mismatches=0` | **PASS** same |

XOR every INSTR frame: 16×16 `1611165732`; 128×128 `271605808`. Isolated cold: C_PREP **1 161** / **69 666**, C2_dstart **456** / **23 504**, C2_dstart_drain **5 631** / **436 395**, C_sw **8 360** / **640 089**.

P / `start_occ` / drain from **PINGPONG**; FU from **INSTR**. drain/P = raw/16.

16×16:

| frame | pack | start_occ | FU_instr | drain (raw) | drain/P | F_n | vs next pack |
|------:|-----:|----------:|---------:|------------:|--------:|----:|--------------|
| 1 | 1 320 | 35 | 587 | 4 764 | 297.75 | **884.75** | pack (1 199) |
| 2 | 1 199 | 12 | 516 | 4 768 | 298 | **814** | pack (1 089) |
| 3 | 1 089 | 12 | 303 | 4 720 | 295 | **598** | pack (864) |
| 4 | 864 | 12 | 318 | 5 212 | 325.75 | **643.75** | — |

128×128:

| frame | pack | start_occ | FU_instr | drain (raw) | drain/P | F_n | vs next pack |
|------:|-----:|----------:|---------:|------------:|--------:|----:|--------------|
| 1 | 69 452 | 13 | 38 678 | 381 139 | 23 821.1875 | **62 499.1875** | pack (88 110) |
| 2 | 88 110 | 13 | 38 170 | 381 090 | 23 818.125 | **61 988.125** | pack (87 979) |
| 3 | 87 979 | 13 | 38 170 | 381 090 | 23 818.125 | **61 988.125** | pack (87 975) |
| 4 | 87 975 | 38 | 22 414 | 365 264 | 22 829 | **45 243** | — |

Every overlapped pair is **pack-limited**.

| IMG | T_4 | O_4 | S_4 | wall (full scalar drain) |
|-----|----:|----:|----:|-------------------------:|
| 16×16 | **5 115.75** | 2 296.75 | **6.54×** | **24 597** |
| 128×128 | **378 759** | 186 475.4375 | **6.76×** | **1 866 091** |

##### P=4 — gates (same five as the P=8 non-blocking run)

Timed wall = `MODE_C4_PINGPONG`. FU and gates 4–5 = `MODE_C4_INSTR` (its wall is **not** mixed into T_4).

| gate | 16×16 | 128×128 | evidence |
|------|-------|---------|----------|
| 1 Buffer handoff | **PASS** | **PASS** | 4 checks; never pack a buffer with an outstanding fetch (`WIN_START_STALL` path + `g_fetch_out`) |
| 2 start-while-busy | **PASS** | **PASS** | `G2=PASS(WIN_START_STALL)` on both ELFs |
| 3 Golden + isolate | **PASS** (4 frames) | **PASS** (4 frames) | n=nwin=196 / 15 876 every frame; isolate `mism=0` (packing n+1 does not change frame n) |
| 4 FU XOR vs CPU | **PASS** | **PASS** | INSTR `fu_xor = cpu_xor` every frame (16×16 `1611165732`; 128×128 `271605808`) |
| 5 counters | **PASS** (INSTR) | **PASS** (INSTR) | after clear, zeros; after complete, puts=`NBEATS` (64 / 4096) and `rg_win_count`=`NWIN` (196 / 15 876) |

**32-seq stress (`MODE_C4_STRESS`) — PASS both sizes** after sampling sel 12 during pack (same helper as INSTR). `GATE3: seqs=32 frames=128 mismatches=0`, golden **PASS**. First-cut slack abort (`fu_host` included pack-after-complete) is gone. Timed PINGPONG still does not poll sel 12 inside the pack loop.

##### P=4 — isolated cold

| IMG | C_PREP | C2_dstart | C2_dstart_drain | C_sw | golden |
|-----|-------:|----------:|----------------:|-----:|--------|
| 16×16 | **1 483** | **814** | **5 989** | **8 456** | PASS |
| 128×128 | **89 412** | **44 126** | **443 144** | **654 292** | PASS |

C2_dstart_drain golden PASS at both sizes (P=4 `STRIP_BEATS=1`, same as P=8).

##### P=4 — per frame

P / `start_occ` / raw drain from **PINGPONG**; FU from **INSTR**. drain/P = raw/4.

16×16 (NBEATS=64, NWIN=196):

| frame | pack | start_occ | FU_instr | drain (raw) | drain/P | F_n = FU+drain/P | vs next pack |
|------:|-----:|----------:|---------:|------------:|--------:|-----------------:|--------------|
| 1 | 1 720 | 12 | 971 | 4 571 | 1 142.75 | **2 113.75** | F_1 > C_prep,2 (1 970) |
| 2 | 1 970 | 12 | 1 043 | 4 525 | 1 131.25 | **2 174.25** | F_2 > C_prep,3 (1 837) |
| 3 | 1 837 | 12 | 445 | 4 525 | 1 131.25 | **1 576.25** | F_3 > C_prep,4 (1 274) |
| 4 | 1 274 | 35 | 383 | 4 396 | 1 099 | **1 482** | — |

128×128 (NBEATS=4096, NWIN=15 876):

| frame | pack | start_occ | FU_instr | drain (raw) | drain/P | F_n | vs next pack |
|------:|-----:|----------:|---------:|------------:|--------:|----:|--------------|
| 1 | 93 452 | 12 | 72 510 | 349 335 | 87 333.75 | **159 843.75** | F_1 > C_prep,2 (131 231) |
| 2 | 131 231 | 12 | 72 256 | 349 289 | 87 322.25 | **159 578.25** | F_2 > C_prep,3 (131 140) |
| 3 | 131 140 | 12 | 72 256 | 349 289 | 87 322.25 | **159 578.25** | F_3 > C_prep,4 (131 135) |
| 4 | 131 135 | 37 | 44 174 | 365 239 | 91 309.75 | **135 483.75** | — |

Every overlapped pair is limited by **F_n**, not the next pack — packing has **not** become the limit at P=4.

T_4 = C_prep,1 + max(F_1,C_prep,2) + max(F_2,C_prep,3) + max(F_3,C_prep,4) + F_4  
O_4 = min(F_1,C_prep,2) + min(F_2,C_prep,3) + min(F_3,C_prep,4)  
S_4 = 4 × C_sw / T_4

| IMG | T_4 | O_4 | S_4 | wall (full scalar drain) |
|-----|----:|----:|----:|-------------------------:|
| 16×16 | **9 066.25** | 5 081 | **3.73×** | **25 666** |
| 128×128 | **707 936** | 393 506 | **3.70×** | **1 944 773** |

##### Comparison across P=4 / P=8 / P=16

P=8 numbers are the logged lean run (drain/8). P=16 T_4 ignores Gate 5. drain/P is timed frame 2.

**16×16**

| P | C_PREP | C2_dstart | drain/P | T_4 | C_sw | S_4 |
|--:|-------:|----------:|--------:|----:|-----:|----:|
| 4 | 1 483 | 814 | 1 131.25 | **9 066.25** | 8 456 | **3.73×** |
| 8 | 1 204 | 470 | 596 | **5 650.5** | 8 336 | **5.90×** |
| 16 | 1 161 | 456 | 298 | **5 115.75** | 8 360 | **6.54×** |

**128×128**

| P | C_PREP | C2_dstart | drain/P | T_4 | C_sw | S_4 |
|--:|-------:|----------:|--------:|----:|-----:|----:|
| 4 | 89 412 | 44 126 | 87 322.25 | **707 936** | 654 292 | **3.70×** |
| 8 | 76 170 | 23 652 | 47 636.25 | **420 200** | 644 241 | **6.13×** |
| 16 | 69 666 | 23 504 | 23 818.125 | **378 759** | 640 089 | **6.76×** |

**How S_4 changes with P.** P=4 → P=8: **3.73× → 5.90×** and **3.70× → 6.13×**. P=8 → P=16: only **5.90× → 6.54×** and **6.13× → 6.76×**. C2_dstart at P=16 (**456** / **23 504**) matches P=8 (**470** / **23 652**) because both use 32 / 2048 D$ beats (`STRIP_BEATS=2` at P=16). drain/P still halves. T_4 barely falls because packing already dominates.

**Limit shift.** P=4: every overlap is F_n-limited (window buffer / drain/P). P=8: packing is the limit on most pairs. P=16: **all** overlapped pairs are pack-limited.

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

Stage 0 MMIO harness remains under `INCLUDE_ACCEL0`. E4 uses **`-D ISA_WIN`**: decode `win.*` → Stage2 `WindowBuffer` (same `__win_*` names via `.insn`).

### 4.2 Build flags (`RV32ACIMU_Piccolo_verilator/Makefile`)

```make
WINDOW_LB ?= lb_4x4_k3_p4
CUSTOM_DIRS = $(REPO)/window_poc/$(WINDOW_LB)
BSC_COMPILATION_FLAGS += -D INCLUDE_ACCEL0 -D ISA_WIN -cpp -Xcpp -I$(REPO)/window_poc/$(WINDOW_LB)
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
| `sdk/examples/window_poc_e*.c` | Frozen hosts per experiment (see §6.1) |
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

### 6.1 Host ↔ experiment map (frozen on HEAD)

| ID | Host file | HW / build | Notes |
|----|-----------|------------|-------|
| E1 | `sdk/examples/window_poc_e1_mmio.c` | **commit `7b5a885`** MMIO accel0 | Archived source on HEAD; build that commit to reproduce MMIO numbers. |
| E3 | `sdk/examples/window_poc_p2.c` | `WINDOW_LB=lb_4x4_k3_p2` | FILL/STEADY P=2 |
| E4a | `sdk/examples/window_poc_e4a.c` | HEAD `-D ISA_WIN` + `lb_4x4_k3_p4` | pack inside timed `__win_put` |
| E4b | `sdk/examples/window_poc_e4b.c` | same | preprocessed `__win_put_words` loop |
| E4c | `sdk/examples/window_poc_e4c.c` | same | unrolled `win.put` + nop |
| E5a/b | `sdk/examples/window_poc_e5.c` | same + D$ bridge | putptr vs start; **pick start** |
| E7a | `sdk/examples/window_poc_trace.c` | same + SRAM preload/lstart | prints dstart vs lstart + eff% |
| E6/E7b | `sdk/examples/window_poc_16_p8.c` | `WINDOW_LB=lb_16x16_k3_p8` | dstart vs lstart; golden PASS |
| default | `sdk/examples/window_poc.c` | same as E5 | alias of E5 |

Code changes for ISA_WIN + D$ / SRAM live in: `WindowBuffer.bsv`, `CPU_Stage2.bsv`, `CPU.bsv`, `EX_ALU_functions.bsv`, `ISA_Decls.bsv`, `window_intrin.h`, `window_isa.md`, `window_poc/lb_*/linebuffer.bsv`.

### 6.2 Build + run (HEAD ISA_WIN)

```sh
cd Piccolo/builds/RV32ACIMU_Piccolo_verilator
make WINDOW_LB=lb_4x4_k3_p4 compile
rm -rf obj_dir exe_HW_sim && make WINDOW_LB=lb_4x4_k3_p4 simulator
cd ../../sdk

# pick one host:
./piccolo-clang examples/window_poc_e4a.c -o examples/e4a.elf && ./piccolo-run examples/e4a.elf
./piccolo-clang examples/window_poc_e4b.c -o examples/e4b.elf && ./piccolo-run examples/e4b.elf
./piccolo-clang examples/window_poc_e4c.c -o examples/e4c.elf && ./piccolo-run examples/e4c.elf
./piccolo-clang examples/window_poc_e5.c  -o examples/e5.elf  && ./piccolo-run examples/e5.elf
./piccolo-clang examples/window_poc_trace.c -o examples/trace.elf && ./piccolo-run examples/trace.elf

# 16×16 P=8 (E6/E7b):
cd ../builds/RV32ACIMU_Piccolo_verilator
make WINDOW_LB=lb_16x16_k3_p8 compile
rm -rf obj_dir exe_HW_sim && make WINDOW_LB=lb_16x16_k3_p8 simulator
cd ../../sdk
./piccolo-clang examples/window_poc_16_p8.c -o examples/e6.elf && ./piccolo-run examples/e6.elf

# E3 P=2
cd ../builds/RV32ACIMU_Piccolo_verilator
make WINDOW_LB=lb_4x4_k3_p2 compile
rm -rf obj_dir exe_HW_sim && make WINDOW_LB=lb_4x4_k3_p2 simulator
cd ../../sdk
./piccolo-clang examples/window_poc_p2.c -o examples/window_poc_p2.elf
./piccolo-run examples/window_poc_p2.elf
```

### 6.3 E1 MMIO (historical)

```sh
git checkout 7b5a885
cd builds/RV32ACIMU_Piccolo_verilator
make WINDOW_LB=lb_4x4_k3_p4 compile && rm -rf obj_dir exe_HW_sim && make simulator
cd ../../sdk
./piccolo-clang examples/window_poc.c -o examples/window_poc.elf
./piccolo-run examples/window_poc.elf
git checkout main   # return
```

Expect UART `PASS` / `pick: start` (E5) as applicable.

---

## 7. Takeaways for Part II

1. Real **`mkLine`+`mkMerge`** run correctly on Piccolo for **P=4** and **P=2** over the same 4×4 / K=3 golden.  
2. Configuration is selected at **Bluespec compile time** via frozen `params.bsvh` snapshots + cpp branches in `AXI4_Accel.bsv`; software only supplies the matching strip schedule.  
3. Idle path: MMIO ~18k → ISA put (E4b/c) **1768/486** → D$ `putptr` **341** → D$ **`win.start` 211→199 (1-beat)→195 (E5c)** → **E7 `lstart` FU N=7 / idle=3** (4×4).  
4. Merge `win_count` counts **parallel beats** (2 windows each); wrapper `WCTR` counts **individual** windows — both are consistent with four golden 3×3s.  
5. Back-to-back register `win.put` still needs a handshake fix (sticky `WIN_DONE` race); E5b avoids per-strip host puts.  
6. E5c overlap helps modestly on the D$ path; **timed** D$ cost is removed by **E7 private strip SRAM** (`preload` untimed, `lstart` timed).  
7. Efficiency \(\mathrm{eff\%}=(M/N)/P\times100\): E5c ~0.5% → **E7a 14.2%**; on 16×16 P=8, paced **E7 ~5.6%** → **E8 ~9.9%** (FU **N=248** vs **439**); 128×128 **E8b ~11.1%** (**N=17 916** vs paced **26 647**). Host `rdcycle` around `lstart` still includes CPU/I$ overhead; use **FU N** for the generator.  
8. **E7** private SRAM removes D$ from the timed window; **E8** removes the **artificial 12-cycle put gap** by making barrel/merge pipes stall-safe.  
9. Large images need **full-image strip SRAM** + **`lstart`** for E8-style idle wins; matrix **`win.start`** stays DRAM/D$-bound.  
10. **Non-blocking `win.start`** (C4-nb): insn retires in **13–14** cycles; fetch continues on `rg_nb_stream` + `win_mem_tick` in `rl_pipe`. C4 pack∥fetch is real (`pack_while_fu` ≈ FU). First-cut T_4_proj **6734** / **504 513** (S_4 **4.95×** / **5.11×**) vs theory **5.73×** / **6.93×**.  
11. **Lean C4 wall** (no RTL change): pull sel-12 and gate `win.stat` out of `t0..t1`. Timed pack **1 237/1 145/931** and **~92k** (was ~1.3–1.7k and ~123.5k). Wall **24 848** / **1 885 081**. Projection with INSTR FU + timed drain/8: T_4 **5 650.5** / **420 200**, S_4 **5.90×** / **6.13×**. 16×16 T_4 is below theory; 128×128 remaining gap is D$ sharing on pack, not polls.

---

## 8. File index

| Path | Purpose |
|------|---------|
| `src_Testbench/SoC/AXI4_Accel.bsv` | MMIO ↔ mkLine/mkMerge wrapper |
| `builds/RV32ACIMU_Piccolo_verilator/Makefile` | `INCLUDE_ACCEL0`, `WINDOW_LB`, `-cpp` |
| `window_poc/lb_4x4_k3_p4/` | P=4 frozen RTL |
| `window_poc/lb_4x4_k3_p2/` | P=2 frozen RTL |
| `sdk/include/window_intrin.h` | Host API (`put` / `putptr` / `start` / `preload` / `lstart`; sel 12/13) |
| `sdk/examples/window_poc.c` | Default = E5 |
| `sdk/examples/window_poc_e4a.c` | E4a frozen host |
| `sdk/examples/window_poc_e4b.c` | E4b frozen host |
| `sdk/examples/window_poc_e4c.c` | E4c frozen host |
| `sdk/examples/window_poc_e5.c` | E5a/E5b frozen host |
| `sdk/examples/window_poc_trace.c` | E7a 4×4 preload/lstart + eff% |
| `sdk/examples/window_poc_16_p8.c` | E6 / E7 16×16 `dstart` vs paced `lstart` + merge busy |
| `sdk/examples/window_poc_e8.c` | **E8** — full-image `preload`+`lstart`; line/merge exec split |
| `sdk/examples/window_poc_roofline.c` | C1/C2/C_sw/C_PREP/C4 timed + `C4_INSTR` + stress; sel 12/13 |
| `sdk/examples/window_poc_e1_mmio.c` | E1 archive (needs `7b5a885`) |
| `sdk/examples/window_poc_p2.c` | E3 |
| `src_Core/CPU/WindowBuffer.bsv` | Stage2 ISA_WIN box (+putptr/start/preload/lstart + SRAM; `rg_nb_stream`; sel 12/13) |
| `src_Core/CPU/CPU_Stage2.bsv` | WIN + `win_mem_tick` D$ bridge; delayed `wbuf.req`; CPU-first D$ arb |
| `window_poc/lb_*/linebuffer.bsv` | Bypass `inQ`/`shorOut0`; `freeze_perf`; `inQ.clear` |
| `window_poc/window_isa.md` | `win.*` encoding incl. preload/lstart |
| `src_bsc_lib_RTL/RevertReg.v` | Needed for `mkSizedBypassFIFOF` Verilator |
| `../LineBuffer/paper_code/linebuffer.bsv` | Counters + hybrid line buffer |
| `../LineBuffer/paper_code/merger.bsv` | Counters + merge |

*Last updated: 2026-12-24 — P-sweep complete with Gate 5 ignored at P=16; S_4 3.73/5.90/6.54× (16×16) and 3.70/6.13/6.76× (128×128).*

---

## 9. Generalized 3×3 kernel pilot — scalar `win.get` vs SW (`2026-12-26`)

**Question:** does Stage-2 window-buffer scalar drain beat a strong `-O3` scalar software stencil on real 3×3 kernels?

**Commit:** `6ebfdc088cd9b686625ffd07817364c48e0fc083` (`drain-modes`; includes the depth-4 beat-buffer fix). No RTL changes in this experiment.

**Build:** `WINDOW_LB=lb_{16,128}x{16,128}_k3_p8`, `LPACE=0`, `WIN_DRAIN_MODE=scalar`, Verilator `RV32ACIMU`.  
**Host:** `sdk/examples/window_poc_gen_kernels.c`, `piccolo-clang -O3 -DWIN_IMG=16|128 -DWIN_K=3 -DWIN_P=8`.  
**Input:** `image[r][c]=(r+1)*(c+1)%100`, valid interior `(H-2)×(W-2)`. Cold 64 KiB D$ scrub before each timed region; `rdcycle`/`rdinstret`; no UART in the timed window.

**Kernels (uint8 out):** Sobel `|Gx|+|Gy|` (sat 255); 8-bit census/LBP (clockwise from NW, bit=1 iff neighbor ≥ center); 3×3 grayscale erosion (`min` of 9).  
**SW-Naive:** 9 `image[][]` reads per output. **SW-Opt:** sliding-column, 3 new `lbu` per interior pixel. **WB-Scalar:** non-blocking `__win_start` + three inline `win.get` words, unpack in registers (columns right→left, each top→bottom; same as `window_poc_drain.c`). Bit-exact **PASS** on every output pixel, all three kernels, both sizes.

Speedup is `SW / WB` (values **< 1×** mean WB is slower). `wb_drain` excludes strip packing; `wb_e2e` is pack + start + drain. CPI is `cycles/instret` from `cpi_milli/1000`.

### 16×16 (L1 D$-resident; NWIN=196, NBEATS=32)

| Kernel | Impl | cycles | instret | CPI | cyc/win | vs Naive | vs Opt |
|--------|------|------:|--------:|----:|--------:|---------:|-------:|
| Sobel | SW-Naive | 7013 | 6365 | 1.101 | 35 | — | — |
| Sobel | SW-Opt | 7742 | 6919 | 1.118 | 39 | 0.91× | — |
| Sobel | pack | 1176 | 812 | 1.448 | — | — | — |
| Sobel | WB-drain | 12230 | 10338 | 1.183 | 62 | **0.57×** | **0.63×** |
| Sobel | WB-e2e | 13031 | 11148 | 1.168 | 66 | 0.54× | 0.59× |
| Census | SW-Naive | 8960 | 8382 | 1.068 | 45 | — | — |
| Census | SW-Opt | 8974 | 8276 | 1.084 | 45 | 1.00× | — |
| Census | pack | 1150 | 812 | 1.416 | — | — | — |
| Census | WB-drain | 13968 | 12294 | 1.136 | 71 | **0.64×** | **0.64×** |
| Census | WB-e2e | 14813 | 13104 | 1.130 | 75 | 0.60× | 0.61× |
| Erode | SW-Naive | 8892 | 7735 | 1.149 | 45 | — | — |
| Erode | SW-Opt | 8534 | 7783 | 1.096 | 43 | 1.04× | — |
| Erode | pack | 1170 | 812 | 1.440 | — | — | — |
| Erode | WB-drain | 11118 | 9483 | 1.172 | 56 | **0.80×** | **0.77×** |
| Erode | WB-e2e | 11955 | 10293 | 1.161 | 60 | 0.74× | 0.71× |

**`win.stat` (WB-drain):**

| Kernel | lbusy | lidle | lfull | mbusy | midle | mwins | win_count |
|--------|------:|------:|------:|------:|------:|------:|----------:|
| Sobel | 80 | 69227 | 0 | 128 | 69179 | 28 | 196 |
| Census | 80 | 70704 | 0 | 128 | 70656 | 28 | 196 |
| Erode | 80 | 68278 | 0 | 128 | 68230 | 28 | 196 |

### 128×128 (exceeds 4 KiB DM L1 D$; NWIN=15876, NBEATS=2048)

| Kernel | Impl | cycles | instret | CPI | cyc/win | vs Naive | vs Opt |
|--------|------|------:|--------:|----:|--------:|---------:|-------:|
| Sobel | SW-Naive | 548922 | 499737 | 1.098 | 34 | — | — |
| Sobel | SW-Opt | 595312 | 546875 | 1.088 | 37 | 0.92× | — |
| Sobel | pack | 74326 | 53382 | 1.392 | — | — | — |
| Sobel | WB-drain | 947818 | 836302 | 1.133 | 59 | **0.58×** | **0.63×** |
| Sobel | WB-e2e | 1022011 | 889683 | 1.148 | 64 | 0.54× | 0.58× |
| Census | SW-Naive | 685620 | 653730 | 1.048 | 43 | — | — |
| Census | SW-Opt | 684339 | 652726 | 1.048 | 43 | 1.00× | — |
| Census | pack | 74248 | 53382 | 1.390 | — | — | — |
| Census | WB-drain | 1104151 | 992366 | 1.112 | 69 | **0.62×** | **0.62×** |
| Census | WB-e2e | 1178286 | 1045747 | 1.126 | 74 | 0.58× | 0.58× |
| Erode | SW-Naive | 680407 | 580426 | 1.172 | 42 | — | — |
| Erode | SW-Opt | 629315 | 579175 | 1.086 | 39 | 1.08× | — |
| Erode | pack | 74248 | 53382 | 1.390 | — | — | — |
| Erode | WB-drain | 859531 | 746055 | 1.152 | 54 | **0.79×** | **0.73×** |
| Erode | WB-e2e | 933591 | 799436 | 1.167 | 58 | 0.73× | 0.67× |

**`win.stat` (WB-drain):**

| Kernel | lbusy | lidle | lfull | mbusy | midle | mwins | win_count |
|--------|------:|------:|------:|------:|------:|------:|----------:|
| Sobel | 6016 | 1072327 | 877190 | 8192 | 1070151 | 2016 | 15876 |
| Census | 6016 | 1228307 | 1022839 | 8192 | 1226131 | 2016 | 15876 |
| Erode | 6016 | 984121 | 794813 | 8192 | 981945 | 2016 | 15876 |

Logs: `window_poc/drain_modes_logs/genk_16.log`, `genk_128.log`.

### Verdict

- Scalar-drain `win.get` does **not** yield a net speedup on these kernels: WB-drain is **0.57–0.80×** SW-Naive (about **1.25–1.74× slower**). The closest case is erosion (0.80× / 0.79×); Sobel is the worst (0.57× / 0.58×).
- 16×16 (L1-resident) and 128×128 (beyond 4 KiB D$) match qualitatively; leaving L1 does not flip the comparison. SW-Opt only beats Naive on erosion (~4–8%); on Sobel, `-O3` Naive is already stronger than the hand-shifted 3-load inner loop.
- The limiter is **instruction count**, not CPI: WB issues three `win.get` plus unpack/index-walk, so instret is ~1.6× Naive on Sobel (10338 vs 6365 at 16×16; 836k vs 500k at 128×128) at similar CPI (~1.10–1.18). Strip packing is cheap (1.2k / 74k cycles) and is not the bottleneck; including it (`wb_e2e`) makes WB another ~6–8% slower.
- At 128×128, `lfull` is 0.79–1.02 M cycles (`lfull=0` on 16×16): scalar `win.get` backpressure fills mkLine. `lidle` ≫ `lbusy` on both sizes — the FU spends most of the run waiting on the scalar consumer, not producing windows.

---

## 10. Standalone `mkLine`+`mkMerge` pipeline efficiency (`2026-12-29`)

**Question:** with no Piccolo CPU and no L1 D-cache, what is the intrinsic unconstrained cycle cost of the window buffer, and what closed form \(T(W,H,K,P)\) does the RTL obey?

**Harness:** Bluesim `window_poc/TbLineMerge.bsv`. Instantiates snapshot `mkLine` and `mkMerge` only. Driver pushes one packed column strip on every cycle `mkLine.put_ready` is true. Sink pops every `mkMerge.get_beat` on the cycle it is valid (always-ready, zero backpressure). `SHIFT=10` in every snapshot `params.bsvh`. Configure path is the \(P \ge K\) Piccolo contract: `px.configure(W,0,0,P-K+1,P+K-1-K+1,K-1)`, `mx.configure(K,K-1,2^K-1,0,0,W)`. Image `(r+1)*(c+1)%100`. Golden pack: columns right→left, each window top→bottom. Every run below **PASS** with `wins=(W-K+1)*(H-K+1)` and `mism=0`.

**Reproduce:**

```bash
window_poc/run_tb_line_merge.sh
HEIGHT=12 window_poc/run_tb_line_merge.sh 16 3 8
window_poc/run_tb_line_merge.sh 224 3 8
```

Logs: `window_poc/tb_line_merge_logs/*.log`, consolidated `window_poc/tb_line_merge_logs/all_results.txt`.

**Cycle epoch:** `t_start` is the cycle of the first accepted input beat (Bluesim cycle 1 after configure). `T_total = t_end - t_start + 1` through the last valid output beat. `T_valid` counts cycles with a `mkMerge` output beat. `T_warmup = t_first_out - t_start`. `T_tail = t_end - t_last_in`. Steady-state II is the intra-band output gap. `eta_meas = T_valid / T_total`. Ideal valid-window ratio is `(W-K+1)*(H-K+1)/(W*H)`.

### Raw measured table

| W | H | K | P | N_in | T_total | T_valid | T_in_stall | T_warmup | T_tail | II | eta_meas | ideal | wins |
|---:|---:|---:|---:|-----:|--------:|--------:|-----------:|---------:|-------:|---:|---------:|------:|-----:|
| 16 | 16 | 3 | 4 | 64 | 268 | 56 | 2 | 23 | 202 | 4 | 0.2090 | 0.7656 | 196 |
| 32 | 32 | 3 | 4 | 256 | 1036 | 240 | 376 | 23 | 404 | 4 | 0.2317 | 0.8789 | 900 |
| 13 | 13 | 3 | 8 | 26 | 116 | 22 | 0 | 23 | 90 | 4 | 0.1897 | 0.7160 | 121 |
| 14 | 14 | 3 | 8 | 28 | 124 | 24 | 0 | 23 | 96 | 4 | 0.1935 | 0.7347 | 144 |
| 16 | 12 | 3 | 8 | 32 | 140 | 28 | 0 | 23 | 108 | 4 | 0.2000 | 0.7292 | 140 |
| 16 | 16 | 3 | 8 | 32 | 140 | 28 | 0 | 23 | 108 | 4 | 0.2000 | 0.7656 | 196 |
| 16 | 20 | 3 | 8 | 48 | 204 | 42 | 0 | 23 | 156 | 4 | 0.2059 | 0.7875 | 252 |
| 32 | 16 | 3 | 8 | 64 | 268 | 60 | 0 | 23 | 204 | 4 | 0.2239 | 0.8203 | 420 |
| 32 | 32 | 3 | 8 | 128 | 524 | 120 | 112 | 23 | 284 | 4 | 0.2290 | 0.8789 | 900 |
| 64 | 64 | 3 | 8 | 512 | 2060 | 496 | 1075 | 23 | 473 | 4 | 0.2408 | 0.9385 | 3844 |
| 128 | 128 | 3 | 8 | 2048 | 8204 | 2016 | 5683 | 23 | 473 | 4 | 0.2457 | 0.9690 | 15876 |
| 224 | 224 | 3 | 8 | 6272 | 25100 | 6216 | 18355 | 23 | 473 | 4 | 0.2476 | 0.9822 | 49284 |
| 227 | 227 | 3 | 8 | 6583 | 26344 | 6525 | 19288 | 23 | 473 | 4 | 0.2477 | 0.9825 | 50625 |
| 16 | 16 | 3 | 16 | 16 | 76 | 14 | 0 | 23 | 60 | 4 | 0.1842 | 0.7656 | 196 |
| 16 | 16 | 5 | 8 | 32 | 140 | 24 | 0 | 31 | 108 | 4 | 0.1714 | 0.5625 | 144 |
| 16 | 24 | 5 | 8 | 48 | 204 | 36 | 0 | 31 | 156 | 4 | 0.1765 | 0.6250 | 240 |
| 32 | 32 | 5 | 8 | 128 | 524 | 112 | 112 | 31 | 284 | 4 | 0.2137 | 0.7656 | 784 |
| 64 | 64 | 5 | 8 | 512 | 2060 | 480 | 1075 | 31 | 473 | 4 | 0.2330 | 0.8789 | 3600 |
| 32 | 32 | 5 | 16 | 64 | 268 | 56 | 0 | 31 | 204 | 4 | 0.2090 | 0.7656 | 784 |

Required snapshots `lb_16x16_k3_p8` and `lb_128x128_k3_p8` are the 16×16 / 128×128 K=3 P=8 rows. Extra generator points include 32×32 and 64×64 K=3 P=8 and 32×32 K=5 P=8. Remainder heights (`H % P ≠ 0`) pad the last band to `P` rows; cycle counts follow `ceil(H/P)` bands, and the golden checker counts only the `H-K+1` valid output rows.

`T_in_stall=0` on maps whose input stream fits in the line-buffer input queue plus in-flight pipe (`N_in` small). Larger maps stall the always-ready driver because `mkMerge` retires one column every **4** cycles. That stall is intrinsic to this RTL pair under unconstrained feed.

### Closed-form cycle formula (0-cycle residual)

Measured constants on every PASS row: steady-state **II = 4**, **SHIFT = 10**. Let

\[
N_B=\lceil H/P\rceil,\qquad N_{in}=N_B\cdot W.
\]

**Valid output beats** (FILL then STEADY, one beat per output column per band):

\[
T_{valid}(W,H,K,P)=N_B\cdot(W-K+1).
\]

**Warm-up** from first input beat to first valid output beat, separating K-column fill from barrel/pipeline latency:

\[
T_{warmup}(K)=SHIFT+1+II\cdot K=11+4K.
\]

K=3 → 23; K=5 → 31. Independent of W, H, and P on the measured set.

**Band-boundary gap** between the last output of band \(b\) and the first output of band \(b+1\):

\[
G(K)=II\cdot K=4K
\]

(K=3 → 12, K=5 → 20). Intra-band gap is II=4, so each extra band adds \(G-II=II\cdot(K-1)\) cycles beyond a continuous II=4 stream.

**Total cycles**, first input through last output, inclusive:

\[
\begin{aligned}
T_{total}(W,H,K,P)
&=T_{warmup}+1+II\cdot(T_{valid}-1)+(N_B-1)\cdot(G-II)\\
&=(SHIFT+1+II\cdot K)+1+II\cdot\bigl(N_B(W-K+1)-1\bigr)+(N_B-1)\cdot II\cdot(K-1).
\end{aligned}
\]

The K terms cancel, leaving the reduced exact form used for projections:

\[
T_{total}(W,H,K,P)=II\cdot N_{in}+SHIFT+2=4\cdot\lceil H/P\rceil\cdot W+12.
\]

`SHIFT+2=12` is the constant pipeline latency \(\delta\) after counting every input column at II=4. `T_valid` still carries K and W; H and P enter through \(N_B=\lceil H/P\rceil\).

**Residual:** predicted vs measured `T_total`, `T_valid`, and `T_warmup` match with **0-cycle error** on all **19** rows above (including remainder 13×13, 14×14, 16×12, 16×20, rectangular 32×16, P=4/8/16, K=3/5, and 224/227).

As \(W,H\to\infty\), `eta_meas → 1/II = 0.25`. Large-map `eta_meas` sits near 0.25 even when the ideal window ratio is >0.98, because each output beat occupies 4 cycles.

K=11 was not run on the stock merger IFC: `configure` takes `Bit#(8)` for the `2^K-1` mask, and `OutBits=256` cannot hold an 11×11×8 window. K=11 rows below are the same formula with P=16 so that \(P\ge K\).

### Projected workload efficiency

One spatial plane per `T_total`. `C*T_total` is C sequential planes. P=8 for K≤5 (Piccolo default snapshots). P=16 for K=11.

| Workload | W×H×C | K | P | N_B | T_valid | T_total | eta | ideal | C·T_total | Source |
|----------|------:|--:|--:|----:|--------:|--------:|----:|------:|----------:|--------|
| Gaussian Blur | 1920×1080×3 | 3 | 8 | 135 | 258930 | 1036812 | 0.2497 | 0.9971 | 3110436 | formula |
| Gaussian Blur | 1920×1080×3 | 11 | 16 | 68 | 129880 | 522252 | 0.2487 | 0.9856 | 1566756 | formula (K=11 extrap.) |
| Generic Filter | 7680×4320×3 | 5 | 8 | 540 | 4145040 | 16588812 | 0.2499 | 0.9986 | 49766436 | formula |
| Generic Filter | 720×480×3 | 5 | 8 | 60 | 42960 | 172812 | 0.2486 | 0.9862 | 518436 | formula |
| AlexNet Conv1 | 227×227×3 | 11 | 16 | 15 | 3255 | 13632 | 0.2388 | 0.9138 | 40896 | formula (K=11 extrap.) |
| AlexNet Conv3 | 13×13×256 | 3 | 8 | 2 | 22 | 116 | 0.1897 | 0.7160 | 29696 | **RTL measured** |
| VGG16 Conv1_1 | 224×224×3 | 3 | 8 | 28 | 6216 | 25100 | 0.2476 | 0.9822 | 75300 | **RTL measured** |
| VGG16 Conv5_3 | 14×14×512 | 3 | 8 | 2 | 24 | 124 | 0.1935 | 0.7347 | 63488 | **RTL measured** |

Full-HD / 8K planes sit at **eta ≈ 0.25**. Tiny conv maps (13×13, 14×14) sit near **0.19** because warm-up and the K-dependent band gap are a larger fraction of `T_total`. The ideal window ratio stays high on large maps; the RTL beat efficiency is set by II=4.

---

## 11. Standalone window-buffer efficiency after removing the 4-cycle interval (`2026-12-29`)

**Question:** what is the measured efficiency of `mkLine`+`mkMerge` once the 4-cycle output interval seen in §10 is found and removed? Every cycle count and counter below comes from Bluesim RTL simulation. There are no projections. Percentages and differences are arithmetic on measured counts.

Base: `main` @ `026512c`. All runs: one 8-bit plane, unit stride, valid windows only.

### Method

- `window_poc/TbLineMerge.bsv` instantiates `mkLine` and `mkMerge` directly. The driver offers one strip on every cycle while input remains, and the sink takes every `get_beat` on the cycle it is available.
- Each configuration is built twice by `gen_lb_snapshot.py --tb baseline|fixed`. `baseline` is the unmodified §10 RTL. It reproduced the §10 `T_total` and `T_valid` counts on all 10 configurations shared with `window_poc/tb_line_merge_logs/all_results.txt`.
- `T_total`: first accepted input strip through last valid output beat, inclusive. `T_active`: cycles in that span with a valid `mkMerge` beat. Efficiency = `T_active / T_total`.
- The idle remainder is split with no overlap, and the testbench checks that `T_active + warmup + refill + other = T_total`:
  - `warmup` = `t_first_out − t_start`. For P < K, `fill` is the number of cycles from `t_start` through acceptance of the last strip of the store-only fill sweeps, and `lat` is the rest of `warmup`.
  - `lat` therefore holds the `K−1` column fill of the first band together with pipeline latency. The ports do not separate these two.
  - `refill` = idle cycles between the last beat of one band and the first beat of the next.
  - `other` = idle cycles between beats inside a band.
- `II` = measured distance in cycles between consecutive beats inside a band. Minimum and maximum II were equal in every run.
- `offered` counts cycles in which the driver held a strip out; `accepted` counts strips taken. `wins` is useful windows; `peak` = `T_active × P`. `L busy` and `M busy` are the internal `busy_cycles` counters over `[t_start, t_end]`.
- When `H % P ≠ 0` the last band is zero-padded and only its useful lanes count as windows. Its beats still count in `T_active`.
- Every output beat is dumped, and the Python reference in `tb_line_merge_suite.py` compares every byte of every window. The input is an asymmetric 8-bit pattern, so swapped rows and columns are caught. The testbench also waits 64 cycles past `t_end` to catch extra beats. All 58 runs passed with zero mismatches.

Reproduce with `window_poc/run_tb_line_merge.sh` (or `window_poc/run_tb_line_merge.sh W H K P` for one point). Outputs in `window_poc/tb_line_merge_ii/`: `results.csv` (one row per run), `logs/`, `sched/`, `skipped.csv`.

### Cause and fix of the 4-cycle interval

**Cause.** `bsc -show-schedule` and `-show-rule-rel` confirm the suspected conflict. Every pipeline stage in `mkMerge` calls `pw_active.send` on one shared `PulseWire`, and `send` conflicts with itself. Each strip crosses four stages (`_Load` → `_Load2` → `_activate2` → `_activate11_fill`/`_activate11_emit`). Only one of them could fire per cycle, so one strip advanced every 4 cycles. `-show-rule-rel` lists `pw_active.wset vs. pw_active.wset` as a conflict in both orders. The baseline counters show the same thing: the 8192 `mkMerge` busy cycles for 2048 strips equal one cycle per stage per strip. `mkLine` had the same conflict (warning G0010): `load_when_P_more_K_store_overlap` and `load_steady_state_overlap_enq` blocked the other `mkLine` stages. The barrel shifters and the testbench had no blocking rules.

**Fix.** `fix_schedule()` in `gen_lb_snapshot.py` gives each of these rules (5 in `mkMerge`, 7 in `mkLine`) its own `PulseWire` and ORs them. The rule conditions, state and datapath are unchanged. In the fixed build, no module has any blocking rule.

**Counter meaning.** `rl_perf_count` still counts a cycle as busy when at least one stage fires. The values drop because stages now overlap (16×16, K=3, P=8: `L busy` 80 → 54, `M busy` 128 → 38). Busy counts from before and after the fix should not be compared as amounts of work.

**Result.** Steady-state II went from **4** to **1** in all 29 configurations. With the fix, `other` = 0 and offered = accepted in every run.

**Scope.** The fix is applied when the generator is called with `--tb fixed`. The plain `gen_lb_snapshot.py W K P` call and the checked-in `window_poc/lb_*` snapshots still produce the unfixed RTL, because `drain_modes_validate.sh` and `testbench_piccolo.sh` regenerate those snapshots for SoC builds. The fixed modules were not built or tested inside the Piccolo SoC.

### Supported configurations and P < K settings

`tb_config()` in `gen_lb_snapshot.py` checks each case before a build. Limits read from the RTL and generator:

| Limit | Source | Accepted |
|-------|--------|----------|
| 10-bit `image_width`, `cx0`–`cx2` | `linebuffer.bsv` | W ≤ 1023 (640 is accepted) |
| 4096-entry overlap BRAM FIFO | `linebuffer.bsv` | W ≤ 4096 |
| 16-bit flow counters `fl_*` | `linebuffer.bsv` | only compared pairwise for `drained`; no run here exceeds 65535 strips |
| 2-bit `loop_over`, `th` | `linebuffer.bsv` | `loop_over` ≤ 3 |
| `WORDSIZE` = 32 | `gen_lb_snapshot.py` | `(K−1)·8 ≤ 32`, so K ≤ 5; also `(P+K−1)·8 ≥ 32` for `truncate`/`zeroExtend` |
| `OutBits` = 256 | `gen_lb_snapshot.py` | `K·K·8 ≤ 256`, so K ≤ 5 |
| mask `m` is `Bit#(8)`, `iter` `UInt#(4)` | `mkMerge.configure` | K ≤ 8 |

For P ≥ K the generator keeps the existing settings: `loop_over=0, s1=0, s2=P−K+1, s3=P, s4=K−1`.

For P < K, `mkLine` needs F = `(K−1)/P` store-only sweeps before the first output sweep. Each later strip then yields P windows. The generator sets:

- `loop_over`. The first sweep does not advance `th`, so `loop_over=1` gives 1 fill sweep and `loop_over=L≥2` gives L+1. F=2 cannot be expressed, and the 2-bit fields stop at F=4.
- `s1=P`, used only when F>1. `s1` doubles after each concatenating sweep, so only offsets P and 2P line up and F=4 fails.
- `s3=P` (advance of the stored overlap per band) and `s4=F·P` (left shift of the new strip). `s2=P`; `shift_right` is unused in this mode.
- F·P must equal K−1, because `REPLPADD = P+K−1` leaves no room for more stored rows.
- Input sweeps = `ceil(H/P)`, of which the first F produce no output.

| K | P | F | loop_over | s1 | s2 | s3 | s4 |
|--:|--:|--:|--:|--:|--:|--:|--:|
| 3 | 2 | 1 | 1 | 2 | 2 | 2 | 2 |
| 5 | 4 | 1 | 1 | 4 | 4 | 4 | 4 |

`WindowBuffer.bsv` uses `(loop_over=1, s1=1, s2=P, s3=P, s4=K−1)` for any P < K. That agrees with these two cases on every field that is used when F=1, but it is correct only for F=1.

### Skipped cases

| W×H | K | P | Reason |
|-----|--:|--:|--------|
| 128×128 | 3 | 1 | Needs 2 fill sweeps, which `loop_over` cannot express. `MEMIN`=24 is also narrower than `WORDSIZE`=32, so `mkLine` does not elaborate. |
| 128×128 | 5 | 1 | Needs 4 fill sweeps. `loop_over=3` runs 4, but `s1` doubles (1, 2, 4), so the fourth sweep is stored at row 4 instead of 3. |
| 128×128 | 5 | 2 | Needs 2 fill sweeps; the RTL performs 1 or 3. Running 3 would store 48 bits in a 32-bit `WORDSIZE`. |

### Results: fixed design

#### P sweep (128×128)

| W×H | K | P | T_total | T_active | eff % | II | warmup | fill | lat | refill | other | offered | accepted | wins | peak | L busy | M busy |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 128×128 | 3 | 2 | 8218 | 7938 | 96.59 | 1 | 156 | 128 | 28 | 124 | 0 | 8192 | 8192 | 15876 | 15876 | 8214 | 8067 |
| 128×128 | 3 | 4 | 4122 | 4032 | 97.82 | 1 | 17 | 0 | 17 | 73 | 0 | 4096 | 4096 | 15876 | 16128 | 4118 | 4102 |
| 128×128 | 3 | 8 | 2074 | 2016 | 97.20 | 1 | 17 | 0 | 17 | 41 | 0 | 2048 | 2048 | 15876 | 16128 | 2070 | 2054 |
| 128×128 | 3 | 16 | 1050 | 1008 | 96.00 | 1 | 17 | 0 | 17 | 25 | 0 | 1024 | 1024 | 15876 | 16128 | 1046 | 1030 |
| 128×128 | 5 | 4 | 4122 | 3844 | 93.26 | 1 | 158 | 128 | 30 | 120 | 0 | 4096 | 4096 | 15376 | 15376 | 4118 | 3971 |
| 128×128 | 5 | 8 | 2074 | 1984 | 95.66 | 1 | 19 | 0 | 19 | 71 | 0 | 2048 | 2048 | 15376 | 15872 | 2070 | 2054 |
| 128×128 | 5 | 16 | 1050 | 992 | 94.48 | 1 | 19 | 0 | 19 | 39 | 0 | 1024 | 1024 | 15376 | 15872 | 1046 | 1030 |

#### Frame-size sweep (P=8)

| W×H | K | P | T_total | T_active | eff % | II | warmup | fill | lat | refill | other | offered | accepted | wins | peak | L busy | M busy |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 128×128 | 3 | 8 | 2074 | 2016 | 97.20 | 1 | 17 | 0 | 17 | 41 | 0 | 2048 | 2048 | 15876 | 16128 | 2070 | 2054 |
| 128×128 | 5 | 8 | 2074 | 1984 | 95.66 | 1 | 19 | 0 | 19 | 71 | 0 | 2048 | 2048 | 15376 | 15872 | 2070 | 2054 |
| 13×13 | 3 | 8 | 52 | 22 | 42.31 | 1 | 17 | 0 | 17 | 13 | 0 | 26 | 26 | 121 | 176 | 48 | 32 |
| 14×14 | 3 | 8 | 54 | 24 | 44.44 | 1 | 17 | 0 | 17 | 13 | 0 | 28 | 28 | 144 | 192 | 50 | 34 |
| 16×16 | 3 | 8 | 58 | 28 | 48.28 | 1 | 17 | 0 | 17 | 13 | 0 | 32 | 32 | 196 | 224 | 54 | 38 |
| 32×32 | 3 | 8 | 154 | 120 | 77.92 | 1 | 17 | 0 | 17 | 17 | 0 | 128 | 128 | 900 | 960 | 150 | 134 |
| 64×64 | 3 | 8 | 538 | 496 | 92.19 | 1 | 17 | 0 | 17 | 25 | 0 | 512 | 512 | 3844 | 3968 | 534 | 518 |
| 224×224 | 3 | 8 | 6298 | 6216 | 98.70 | 1 | 17 | 0 | 17 | 65 | 0 | 6272 | 6272 | 49284 | 49728 | 6294 | 6278 |
| 256×256 | 3 | 8 | 8218 | 8128 | 98.90 | 1 | 17 | 0 | 17 | 73 | 0 | 8192 | 8192 | 64516 | 65024 | 8214 | 8198 |
| 512×512 | 3 | 8 | 32794 | 32640 | 99.53 | 1 | 17 | 0 | 17 | 137 | 0 | 32768 | 32768 | 260100 | 261120 | 32790 | 32774 |
| 640×480 | 3 | 8 | 38426 | 38280 | 99.62 | 1 | 17 | 0 | 17 | 129 | 0 | 38400 | 38400 | 304964 | 306240 | 38422 | 38406 |
| 13×13 | 5 | 8 | 52 | 18 | 34.62 | 1 | 19 | 0 | 19 | 15 | 0 | 26 | 26 | 81 | 144 | 48 | 32 |
| 14×14 | 5 | 8 | 54 | 20 | 37.04 | 1 | 19 | 0 | 19 | 15 | 0 | 28 | 28 | 100 | 160 | 50 | 34 |
| 16×16 | 5 | 8 | 58 | 24 | 41.38 | 1 | 19 | 0 | 19 | 15 | 0 | 32 | 32 | 144 | 192 | 54 | 38 |
| 32×32 | 5 | 8 | 154 | 112 | 72.73 | 1 | 19 | 0 | 19 | 23 | 0 | 128 | 128 | 784 | 896 | 150 | 134 |
| 64×64 | 5 | 8 | 538 | 480 | 89.22 | 1 | 19 | 0 | 19 | 39 | 0 | 512 | 512 | 3600 | 3840 | 534 | 518 |
| 224×224 | 5 | 8 | 6298 | 6160 | 97.81 | 1 | 19 | 0 | 19 | 119 | 0 | 6272 | 6272 | 48400 | 49280 | 6294 | 6278 |
| 256×256 | 5 | 8 | 8218 | 8064 | 98.13 | 1 | 19 | 0 | 19 | 135 | 0 | 8192 | 8192 | 63504 | 64512 | 8214 | 8198 |
| 512×512 | 5 | 8 | 32794 | 32512 | 99.14 | 1 | 19 | 0 | 19 | 263 | 0 | 32768 | 32768 | 258064 | 260096 | 32790 | 32774 |
| 640×480 | 5 | 8 | 38426 | 38160 | 99.31 | 1 | 19 | 0 | 19 | 247 | 0 | 38400 | 38400 | 302736 | 305280 | 38422 | 38406 |

#### Height not divisible by P (W=128, K=3, P=8)

| W×H | K | P | T_total | T_active | eff % | II | warmup | fill | lat | refill | other | offered | accepted | wins | peak | L busy | M busy |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 128×128 | 3 | 8 | 2074 | 2016 | 97.20 | 1 | 17 | 0 | 17 | 41 | 0 | 2048 | 2048 | 15876 | 16128 | 2070 | 2054 |
| 128×129 | 3 | 8 | 2202 | 2142 | 97.28 | 1 | 17 | 0 | 17 | 43 | 0 | 2176 | 2176 | 16002 | 17136 | 2198 | 2182 |
| 128×130 | 3 | 8 | 2202 | 2142 | 97.28 | 1 | 17 | 0 | 17 | 43 | 0 | 2176 | 2176 | 16128 | 17136 | 2198 | 2182 |
| 128×132 | 3 | 8 | 2202 | 2142 | 97.28 | 1 | 17 | 0 | 17 | 43 | 0 | 2176 | 2176 | 16380 | 17136 | 2198 | 2182 |
| 128×135 | 3 | 8 | 2202 | 2142 | 97.28 | 1 | 17 | 0 | 17 | 43 | 0 | 2176 | 2176 | 16758 | 17136 | 2198 | 2182 |

### Results: baseline (unfixed) design

#### P sweep (128×128)

| W×H | K | P | T_total | T_active | eff % | II | warmup | fill | lat | refill | other | offered | accepted | wins | peak | L busy | M busy |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 128×128 | 3 | 2 | 32407 | 7938 | 24.49 | 4 | 162 | 128 | 34 | 682 | 23625 | 31934 | 8192 | 15876 | 15876 | 24320 | 32256 |
| 128×128 | 3 | 4 | 16396 | 4032 | 24.59 | 4 | 23 | 0 | 23 | 341 | 12000 | 15923 | 4096 | 15876 | 16128 | 12160 | 16384 |
| 128×128 | 3 | 8 | 8204 | 2016 | 24.57 | 4 | 23 | 0 | 23 | 165 | 6000 | 7731 | 2048 | 15876 | 16128 | 6016 | 8192 |
| 128×128 | 3 | 16 | 4108 | 1008 | 24.54 | 4 | 23 | 0 | 23 | 77 | 3000 | 3635 | 1024 | 15876 | 16128 | 2944 | 4096 |
| 128×128 | 5 | 4 | 16023 | 3844 | 23.99 | 4 | 170 | 128 | 42 | 570 | 11439 | 15551 | 4096 | 15376 | 15376 | 12032 | 15872 |
| 128×128 | 5 | 8 | 8204 | 1984 | 24.18 | 4 | 31 | 0 | 31 | 285 | 5904 | 7731 | 2048 | 15376 | 15872 | 6016 | 8192 |
| 128×128 | 5 | 16 | 4108 | 992 | 24.15 | 4 | 31 | 0 | 31 | 133 | 2952 | 3635 | 1024 | 15376 | 15872 | 2944 | 4096 |

#### Frame-size sweep (P=8)

| W×H | K | P | T_total | T_active | eff % | II | warmup | fill | lat | refill | other | offered | accepted | wins | peak | L busy | M busy |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 128×128 | 3 | 8 | 8204 | 2016 | 24.57 | 4 | 23 | 0 | 23 | 165 | 6000 | 7731 | 2048 | 15876 | 16128 | 6016 | 8192 |
| 128×128 | 5 | 8 | 8204 | 1984 | 24.18 | 4 | 31 | 0 | 31 | 285 | 5904 | 7731 | 2048 | 15376 | 15872 | 6016 | 8192 |
| 13×13 | 3 | 8 | 116 | 22 | 18.97 | 4 | 23 | 0 | 23 | 11 | 60 | 26 | 26 | 121 | 176 | 65 | 104 |
| 14×14 | 3 | 8 | 124 | 24 | 19.35 | 4 | 23 | 0 | 23 | 11 | 66 | 28 | 28 | 144 | 192 | 70 | 112 |
| 16×16 | 3 | 8 | 140 | 28 | 20.00 | 4 | 23 | 0 | 23 | 11 | 78 | 32 | 32 | 196 | 224 | 80 | 128 |
| 32×32 | 3 | 8 | 524 | 120 | 22.90 | 4 | 23 | 0 | 23 | 33 | 348 | 240 | 128 | 900 | 960 | 352 | 512 |
| 64×64 | 3 | 8 | 2060 | 496 | 24.08 | 4 | 23 | 0 | 23 | 77 | 1464 | 1587 | 512 | 3844 | 3968 | 1472 | 2048 |
| 224×224 | 3 | 8 | 25100 | 6216 | 24.76 | 4 | 23 | 0 | 23 | 297 | 18564 | 24627 | 6272 | 49284 | 49728 | 18592 | 25088 |
| 256×256 | 3 | 8 | 32780 | 8128 | 24.80 | 4 | 23 | 0 | 23 | 341 | 24288 | 32308 | 8192 | 64516 | 65024 | 24320 | 32768 |
| 512×512 | 3 | 8 | 131084 | 32640 | 24.90 | 4 | 23 | 0 | 23 | 693 | 97728 | 130611 | 32768 | 260100 | 261120 | 97792 | 131072 |
| 640×480 | 3 | 8 | 153612 | 38280 | 24.92 | 4 | 23 | 0 | 23 | 649 | 114660 | 153139 | 38400 | 304964 | 306240 | 114560 | 153600 |
| 13×13 | 5 | 8 | 116 | 18 | 15.52 | 4 | 31 | 0 | 31 | 19 | 48 | 26 | 26 | 81 | 144 | 65 | 104 |
| 14×14 | 5 | 8 | 124 | 20 | 16.13 | 4 | 31 | 0 | 31 | 19 | 54 | 28 | 28 | 100 | 160 | 70 | 112 |
| 16×16 | 5 | 8 | 140 | 24 | 17.14 | 4 | 31 | 0 | 31 | 19 | 66 | 32 | 32 | 144 | 192 | 80 | 128 |
| 32×32 | 5 | 8 | 524 | 112 | 21.37 | 4 | 31 | 0 | 31 | 57 | 324 | 240 | 128 | 784 | 896 | 352 | 512 |
| 64×64 | 5 | 8 | 2060 | 480 | 23.30 | 4 | 31 | 0 | 31 | 133 | 1416 | 1587 | 512 | 3600 | 3840 | 1472 | 2048 |
| 224×224 | 5 | 8 | 25100 | 6160 | 24.54 | 4 | 31 | 0 | 31 | 513 | 18396 | 24627 | 6272 | 48400 | 49280 | 18592 | 25088 |
| 256×256 | 5 | 8 | 32780 | 8064 | 24.60 | 4 | 31 | 0 | 31 | 589 | 24096 | 32308 | 8192 | 63504 | 64512 | 24320 | 32768 |
| 512×512 | 5 | 8 | 131084 | 32512 | 24.80 | 4 | 31 | 0 | 31 | 1197 | 97344 | 130611 | 32768 | 258064 | 260096 | 97792 | 131072 |
| 640×480 | 5 | 8 | 153612 | 38160 | 24.84 | 4 | 31 | 0 | 31 | 1121 | 114300 | 153139 | 38400 | 302736 | 305280 | 114560 | 153600 |

#### Height not divisible by P (W=128, K=3, P=8)

| W×H | K | P | T_total | T_active | eff % | II | warmup | fill | lat | refill | other | offered | accepted | wins | peak | L busy | M busy |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 128×128 | 3 | 8 | 8204 | 2016 | 24.57 | 4 | 23 | 0 | 23 | 165 | 6000 | 7731 | 2048 | 15876 | 16128 | 6016 | 8192 |
| 128×129 | 3 | 8 | 8716 | 2142 | 24.58 | 4 | 23 | 0 | 23 | 176 | 6375 | 8243 | 2176 | 16002 | 17136 | 6400 | 8704 |
| 128×130 | 3 | 8 | 8716 | 2142 | 24.58 | 4 | 23 | 0 | 23 | 176 | 6375 | 8243 | 2176 | 16128 | 17136 | 6400 | 8704 |
| 128×132 | 3 | 8 | 8716 | 2142 | 24.58 | 4 | 23 | 0 | 23 | 176 | 6375 | 8243 | 2176 | 16380 | 17136 | 6400 | 8704 |
| 128×135 | 3 | 8 | 8716 | 2142 | 24.58 | 4 | 23 | 0 | 23 | 176 | 6375 | 8243 | 2176 | 16758 | 17136 | 6400 | 8704 |

### How efficiency changes (fixed design)

`T_total` exceeds the number of accepted strips by 26 cycles in every run. For K=3 that overhead is the same whether it shows up as warmup and refill (P ≥ K) or mostly as warmup (P < K).

- **P.** Doubling P halves the number of input strips, and `T_total` nearly halves with it. Efficiency dips slightly as P grows (K=3: 97.82% at P=4, 97.20% at P=8, 96.00% at P=16), because the fixed 26-cycle overhead is spread over fewer beats.
- **K.** `T_total` is identical for K=3 and K=5 at the same W, H and P. K=5 spends 2 more cycles per band filling columns, so warmup (+2) and each refill (+2) grow and efficiency falls (128×128, P=8: 97.20% → 95.66%).
- **Frame size.** Efficiency rises steeply with size: 42.31% at 13×13, 77.92% at 32×32, 92.19% at 64×64 and 99.53% at 512×512 for K=3. On 13×13 the 30 idle cycles (17 warmup + 13 refill) outnumber the 22 active ones. Wider frames amortize the per-band `K−1` fill, which is why 640×480 (99.62%) edges out 512×512.
- **First band transition.** With P ≥ K the first transition costs 13 (K=3) or 15 (K=5) idle cycles, against `K−1` later. `load_steady_state` is enabled only after all W overlap entries of the first band have left the 10-stage `shift_right` pipeline, and later bands also pass through the 10-stage `shift_left`. This is structural, so it was left alone.
- **P < K.** The initial fill sweep costs 128 cycles, and `lat` is 28–30 rather than 17–19 because the first band already takes the steady path. Later transitions cost only `K−1` cycles. Efficiency is lower than for the next P up (96.59% for K=3, P=2; 93.26% for K=5, P=4), while lane use is full (`wins` = `peak`). With only one fill sweep supported, the multi-sweep concatenate path was not measured.
- **Partial last band.** H=129…135 all add one full band (128 cycles) and measure 97.28%. Beat efficiency hides the lost lanes: at H=129, 16002 of 17136 lane slots hold useful windows, compared with 15876 of 16128 at H=128.

### Earlier measurements taken with the unfixed RTL

Every Piccolo measurement in this file that uses `mkLine`/`mkMerge` was taken with the shared `pw_active`. It is present in all snapshot revisions from `7b5a885` (E1/E3) through `026512c`. These results were left untouched and should be rechecked with the fixed schedule before reuse:

- §3 **E8** and everything built on it: the C1/C2 roofline runs, C4 ping-pong (blocking, non-blocking, lean) and the C4 P-sweep. E8b `mkMerge` busy = 8192 and `mkLine` busy = 6016 match the unfixed baseline here. §3 attributes the remaining ~10k idle cycles mostly to pipeline drain; the shared wire is another contributor.
- §9 scalar `win.get` pilot (`mbusy` 8192 = 4 × 2048).
- §10: the II=4 constant, the derived formula and the projections all describe the unfixed schedule. The §10 `T_total` formula must not be used for the fixed design.
- §1–§3 E1 and E3–E7 (and E2) also carry the shared wire in the older pre-E8 RTL, which was not measured here. E7's 12-cycle pacing already exceeds the 4-cycle interval.

E0 (stub), C_PREP and the software baselines (C_sw, SW-Naive, SW-Opt) do not exercise this pipeline.

---

## 12. The `pw_active` fix in SoC snapshots (`2026-12-30`)

This supersedes the "Scope" note of the `f026e85` entry above, which said that the fixed modules had not been built inside the Piccolo SoC.

- `gen_lb_snapshot.py W K P` now writes the fixed schedule (one `pw_active` wire per rule), and so do `--tb fixed` and all 19 checked-in `lb_*` snapshots.
- `--baseline` and `--tb baseline` restore the legacy schedule. The standalone 128×128, K=3, P=8 run still gives 2,074 cycles fixed and 8,204 cycles baseline, both with 0 mismatches.

**Busy cycles in the SoC** (`window_poc_drain.c`, K=3, P=8, `LPACE=0`, clang 21.1.8, all GOLDEN PASS). These are the new Gate 9 expectations.

| Frame | Drain mode | mkLine busy | mkMerge busy | Unfixed |
|---|---|---:|---:|---:|
| 16×16 | scalar | 80 | 107 | 80 / 128 |
| 16×16 | vector | 80 | 126 | 80 / 128 |
| 128×128 | scalar | 4,104 | 2,114 | 6,016 / 8,192 |
| 128×128 | vector | 5,528 | 7,684 | 6,016 / 8,192 |

**Why they stay far above the standalone values (54 / 38 and 2,070 / 2,054).** The stages only overlap when strips arrive close together. In the SoC the D$ delivers a strip every 11 to 14 cycles at P=8, unless the buffer is stalled and strips queue up. The unfixed schedule needs 4 cycles per strip, so it already kept up with the D$. In the standalone testbench, with one strip offered every 4, 6, 8, 12, 13 or 14 cycles, the fixed and the unfixed buffer have the same total and busy cycles; they differ at one strip per cycle.

**A fault the fix exposed.** The wrapper requested one beat past the end of the stream, because `rg_dma_req` lags `rg_fetch_idx` by one cycle. At 128×128 scalar the extra beat was counted in the beat XOR (`XOR_FAIL`), although every window was correct. The same program passes with the unfixed schedule, where the timing hides it. `mem_req_valid` now also checks the beat count.

## 13. Table 3 and Table 4 reruns with the fixed schedule (`2026-12-30`)

Verilator RTL simulation, `LPACE=0`, K=3, clang 21.1.8 (the only release line that reproduces the unfixed cycle counts exactly). All golden, gate and stress checks pass.

### Four-frame ping-pong, `window_poc_roofline.c`

Base `26b8400`, branch `rerun/table3-pingpong-fixed`. `T_4` and `S_4` use the estimated vector drain `drain / P`.

| P | 16×16 T_4 | 16×16 C_sw | 16×16 S_4 | 128×128 T_4 | 128×128 C_sw | 128×128 S_4 |
|---:|---:|---:|---:|---:|---:|---:|
| 4 | 9,054 | 8,456 | 3.74× | 707,923 | 654,292 | 3.70× |
| 8 | 5,648 | 8,336 | 5.90× | 420,200 | 644,241 | 6.13× |
| 16 | 5,073 | 8,360 | 6.59× | 379,918 | 640,089 | 6.74× |

The same program files on the same tree without the fix:

| IMG | P | T_4 in the paper | T_4 unfixed (control) | T_4 fixed | Fixed minus control | S_4 control | S_4 fixed |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 16 | 4 | 9,066.25 | 9,066.25 | 9,054.25 | -12 | 3.73× | 3.74× |
| 16 | 8 | 5,650.5 | 5,650.5 | 5,647.5 | -3 | 5.90× | 5.90× |
| 16 | 16 | 5,115.75 | 5,076.75 | 5,072.75 | -4 | 6.59× | 6.59× |
| 128 | 4 | 707,936 | 707,936 | 707,923 | -13 | 3.70× | 3.70× |
| 128 | 8 | 420,200 | 420,200 | 420,200 | +0 | 6.13× | 6.13× |
| 128 | 16 | 378,759 | 379,918 | 379,918 | +0 | 6.74× | 6.74× |

The fix changes `T_4` by at most 13 cycles. The P=16 values differ from the paper on unfixed RTL too; the likely reason is that the original P=16 sweep used an uncommitted test program that ignored Gate 5.

### Six 3×3 kernels, `window_poc_vec_kernels.c`, 128×128, P=8

Base `ccf7e92` with `f026e85` cherry-picked, branch `rerun/table4-vecfu-fixed`. New / old.

| Kernel | Mem-Fed vs Scalar `-O3` | WB+VecFU vs Scalar `-O3` | Drain-Only vs Mem-Fed | End-to-End vs Mem-Fed | [Supp.] Mem-Fed vs SW-Opt | [Supp.] WB+VecFU vs SW-Opt |
|---|---:|---:|---:|---:|---:|---:|
| 3×3 Median | 1.74× / 1.74× | 8.55× / 8.47× | 4.91× / 4.87× | 3.26× / 3.24× | 1.75× | 8.61× |
| Census / LBP | 0.98× / 0.98× | 4.83× / 4.78× | 4.91× / 4.87× | 3.26× / 3.24× | 0.98× | 4.82× |
| Erosion | 0.97× / 0.97× | 4.71× / 4.68× | 4.85× / 4.82× | 3.21× / 3.19× | 0.95× | 4.59× |
| Gaussian | 0.54× / 0.54× | 2.50× / 2.46× | 4.65× / 4.58× | 3.17× / 3.13× | 0.54× | 2.49× |
| Sobel | 0.60× / 0.60× | 1.77× / 1.77× | 2.98× / 2.96× | 2.40× / 2.39× | 0.65× | 1.93× |
| Canny NMS | 0.83× / 0.83× | 1.45× / 1.45× | 1.75× / 1.75× | 1.59× / 1.59× | 0.83× | 1.45× |

At 16×16 all ratios are unchanged to two decimals. Section 12 explains why the fix has so little effect in the SoC.
