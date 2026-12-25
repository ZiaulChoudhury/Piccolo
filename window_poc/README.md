# Window buffer ↔ Piccolo POC (real `mkLine` + `mkMerge`)

**Current feed/drain (drain-modes):** C2_dstart `win.start` only; scalar `win.get` or vector sim consumer. See [`window_isa.md`](window_isa.md) (`WIN_DRAIN_MODE=scalar|vector`) and [`drain_modes_validate.sh`](drain_modes_validate.sh).

**Experiment log (all configs + measured cycles):** [`../piccolo_experiments.md`](../piccolo_experiments.md).  
**ISA encoding:** [`window_isa.md`](window_isa.md) — Near_Mem-class `WindowBuffer` + `win.*`.

**What this is:** Piccolo wraps the paper LineBuffer modules for a **3×3 sliding window over a 4×4 image**. Path A: fabric MMIO `accel0`. Path B (`-D ISA_WIN`): Stage2 `WindowBuffer` + `__win_*` `.insn`.

**Linked modules** (from `LineBuffer/paper_code` via `testbench.sh 4 3 4`):

| Module | Role |
|--------|------|
| `mkLine` | Hybrid column–row line buffer (`linebuffer.bsv`) |
| `mkMerge` | SHOR column→window combiner (`merger.bsv`) |
| `mkBarrelL` / `mkBarrelR` | Shift helpers |

Frozen snapshots:

| Dir | params | Host feed |
|-----|--------|-----------|
| `lb_4x4_k3_p4/` | IMG=4, K=3, P=4, MEMIN=48 | one width sweep, strips height 4 |
| `lb_4x4_k3_p2/` | IMG=4, K=3, P=2, MEMIN=32 | FILL rows 0..1 then STEADY rows 2..3; 2 els/PUT |

```
CPU  --AXI-->  fabric  -->  accel0 @ 0xC000_2000
                              mkLine.put ← strips
                              mkLine.get → mkMerge.put
                              mkMerge.get_0/get_1 → windows
```

## Expected I/O (matches `host.cpp` image + Bluesim)

Image: `image[r][c] = (r+1)*(c+1) % 100`

```
1  2  3  4
2  4  6  8
3  6  9 12
4  8 12 16
```

**Output (both tests):** 4 windows at top-left `(0,0),(1,0),(0,1),(1,1)`, packed **columns right→left**, each top→bottom:

| # | pixels (9) |
|---|------------|
| 0 | 3 6 9  2 4 6  1 2 3 |
| 1 | 6 9 12 4 6 8  2 3 4 |
| 2 | 4 8 12 3 6 9  2 4 6 |
| 3 | 8 12 16 6 9 12 4 6 8 |

### Test 1 — P=4

**Input:** 4 vertical strips (columns 0..3), each height P=4 (48-bit PUT).

### Test 2 — P=2 (parallel host feed)

**Input:** 8 PUTs of height 2 (32-bit): FILL across width for rows 0..1, then STEADY for rows 2..3. Each merge beat yields 2 parallel 3×3 windows (`get_0`, `get_1`).

## Build / run

```sh
# Test 1 (default)
cd Piccolo/builds/RV32ACIMU_Piccolo_verilator
make WINDOW_LB=lb_4x4_k3_p4 compile
rm -rf obj_dir exe_HW_sim && make WINDOW_LB=lb_4x4_k3_p4 simulator

cd ../../sdk
./piccolo-clang examples/window_poc.c -o examples/window_poc.elf
./piccolo-run examples/window_poc.elf

# Test 2 (P=2)
cd ../builds/RV32ACIMU_Piccolo_verilator
make WINDOW_LB=lb_4x4_k3_p2 compile
rm -rf obj_dir exe_HW_sim && make WINDOW_LB=lb_4x4_k3_p2 simulator

cd ../../sdk
./piccolo-clang examples/window_poc_p2.c -o examples/window_poc_p2.elf
./piccolo-run examples/window_poc_p2.elf
```

Expect: `win[0..3] OK` → `window_poc[_p2]: PASS` → sim `PASS`.

## Register map (`0xC0002000`)

| Off | Name | Behavior |
|-----|------|----------|
| 0x00 | CTRL | bit0 soft-reset; bit1 clear_perf |
| 0x04 | STATUS | bit0 put_ready, bit1 get_ready |
| 0x08/0C/10 | CFG_K/P/W | K / P / IMG (from snapshot) |
| 0x18 | PUT_LO | strip bytes 0..3; triggers put when MEMIN≤32 |
| 0x1C | PUT_HI | bytes 4..; triggers put when MEMIN>32 |
| 0x24 | GET | 32-bit window chunk (3 reads = 9 bytes) |
| 0x28 | CTR | PUT count |
| 0x30 | WCTR | windows produced |
| 0x34..0x4C | perf | line/merge busy, idle, full_stall, puts, wins |

## Next

Keep `__win_*` names; move body from MMIO to `.insn` → Piccolo FU decode. Host strip schedule stays the same.
