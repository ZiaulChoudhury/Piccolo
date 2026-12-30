#!/usr/bin/env python3
"""Section 5.2: compare the unfixed runs with every required number. Zero cycles tolerance."""
import re, sys
from pathlib import Path
W = Path(__file__).resolve().parent
G = W / "results/logs/gate"
bad = n = 0
def eq(name, got, want):
    global bad, n
    n += 1; ok = got == want; bad += not ok
    print(f"{'ok  ' if ok else 'DIFF'} {name}: {got}" + ("" if ok else f"  expected {want}"))
def text(f): return (G / f).read_text(errors="replace")
def roof(mode):
    m = re.search(r"ROOF: mode=\S+ .*warm=0 cycles=(\d+) golden=(\w+) mkLine=(\d+)/(\d+) mkMerge=(\d+)/(\d+)", text(f"run_16p8_{mode}.log"))
    return [int(m[1]), m[2], int(m[3]), int(m[5])]
def frames(mode, key): return [int(x) for x in re.findall(rf"^C4_F\d: .*?\b{key}=(\d+)", text(f"run_16p8_{mode}.log"), re.M)]
print("Table 3 gate, 26b8400, 16x16 K=3 P=8")
eq("C_PREP", roof("C_PREP")[:2], [1204, "PASS"])
eq("C2_dstart, mkLine busy, mkMerge busy", roof("C2_DSTART"), [470, "PASS", 80, 128])
eq("C_sw", roof("C_SW")[:2], [8336, "PASS"])
P, D, FU = frames("C4_PINGPONG", "P"), frames("C4_PINGPONG", "drain"), frames("C4_INSTR", "FU")
eq("C4 P", P, [1399, 1237, 1145, 931]); eq("C4 drain", D, [4764, 4768, 4720, 5212]); eq("C4_INSTR FU", FU, [585, 553, 323, 283])
eq("T_4_meas", int(re.search(r"T_4_meas=(\d+)", text("run_16p8_C4_PINGPONG.log"))[1]), 24848)
eq("C4_INSTR gates", re.search(r"C4_GATES: (.*)", text("run_16p8_C4_INSTR.log"))[1].strip(), "G1=PASS G2=PASS(WIN_START_STALL) G3=PASS G4=PASS G5=PASS")
F = [f + d / 8 for f, d in zip(FU, D)]
T4 = P[0] + max(F[0], P[1]) + max(F[1], P[2]) + max(F[2], P[3]) + F[3]
eq("T_4", T4, 5650.5); eq("S_4", f"{4 * 8336 / T4:.2f}", "5.90")
print("Table 4 gate, ccf7e92, 16x16 K=3 P=8")
t = text("veck_mem_16.log")
new = {(k, i): (int(a), int(b)) for k, i, a, b in re.findall(r"KERN (\w+) impl (\w+) cyc=(\d+) instret=(\d+)", t)}
eq("median", [new["median", i][0] for i in ("naive", "vecfu_mem", "wb_vec_drain", "wb_vec_e2e")], [16153, 8842, 1916, 2788])
s = re.search(r"KERN median stat lbusy=(\d+) .*mbusy=(\d+) .*win_count=(\d+)", t); eq("median lbusy, mbusy, win_count", [int(x) for x in s.groups()], [80, 128, 196])
eq("kernels GOLDEN PASS, verify PASS", [len(re.findall(r"KERN \w+ GOLDEN PASS", t)), len(re.findall(r"KERN \w+ verify PASS", t))], [6, 6])
L = (W / "wt_table4/piccolo_experiments.md").read_text().split("\n")
i = next(i for i, x in enumerate(L) if x.startswith("## 10c")); i = next(j for j in range(i, len(L)) if L[j].startswith("### 16×16"))
impl = {"SW-Naive": "naive", "VecFU-Mem": "vecfu_mem", "WB-Vec drain": "wb_vec_drain", "WB-Vec e2e": "wb_vec_e2e"}
rows = [[c.strip() for c in x.strip("|").split("|")] for x in L[i:i + 30]]
rows = [r for r in rows if len(r) > 4 and r[1] in impl]
eq("all Section 10c 16x16 rows with equal cycles and instret", sum(new[r[0].lower(), impl[r[1]]] == (int(r[2]), int(r[3])) for r in rows), 24)
print(f"{'GATE PASS' if not bad else 'GATE FAIL'}: {n - bad} of {n} checks"); sys.exit(bool(bad))
