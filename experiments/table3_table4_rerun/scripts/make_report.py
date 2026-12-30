#!/usr/bin/env python3
"""Fill results/rerun_report.md. Every measured number is computed from the raw logs.
    python3 make_report.py          (from rerun_work/)"""
import re, subprocess
from pathlib import Path
import parse_results as p

W, R = p.W, p.R
out = p.main()
frames, s3 = out["3"]
d4, s4, oc, obs, o9, o9s = out["4"]
S = {(r["img"], r["p"]): r for r in s3}
T = {(r["img"], r["kernel"]): r for r in s4}
NAME = dict(median="3×3 Median", census="Census / LBP", erode="Erosion", gauss="Gaussian", sobel="Sobel", canny="Canny NMS")
ORDER = ["median", "census", "erode", "gauss", "sobel", "canny"]


def n(x):
    return f"{x:,.4f}".rstrip("0").rstrip(".") if isinstance(x, float) else f"{x:,}"


def table(head, rows, left=1):
    return "\n".join(["| " + " | ".join(head) + " |", "|" + "---|" * left + "---:|" * (len(head) - left)]
                     + ["| " + " | ".join(str(c) for c in r) + " |" for r in rows])


def rng(v, f="{:.2f}×"):
    return f"{f.format(min(v))}–{f.format(max(v))}"


def git(wt, *a):
    return subprocess.run(["git", "-C", str(W / wt), *a], check=True, stdout=subprocess.PIPE, text=True).stdout.strip()


# Table 3
t3 = table(["P", "16×16 T_4", "16×16 C_sw", "16×16 S_4", "128×128 T_4", "128×128 C_sw", "128×128 S_4"],
           [[q] + [x for i in (16, 128) for x in (n(S[i, q]["t4_rounded"]), n(S[i, q]["c_sw"]), S[i, q]["s4"] + "×")] for q in (4, 8, 16)], 0)
t3c = table(["IMG", "P", "T_4 old", "T_4 new (unrounded)", "Change", "S_4 old", "S_4 new", "Pairs 1/2/3 limited by"],
            [[r["img"], r["p"], n(float(r["old_t4_unrounded"])), n(r["t4_unrounded"]), f"{100 * (r['t4_unrounded'] / r['old_t4_unrounded'] - 1):+.2f}%",
              r["old_s4"] + "×", r["s4"] + "×", f"{r['limit_1']} / {r['limit_2']} / {r['limit_3']}"] for r in s3], 0)
iso = table(["IMG", "P", "C2_dstart old → new", "C2_dstart_drain old → new", "T_4_meas old → new", "S_meas", "O_4 new", "mkLine busy", "mkMerge busy"],
            [[r["img"], r["p"], f"{n(p.OLD3[r['img'], r['p']][1])} → {n(r['c2_dstart'])}", f"{n(p.OLD3[r['img'], r['p']][2])} → {n(r['c2_dstart_drain'])}",
              f"{n(p.OLD3[r['img'], r['p']][7])} → {n(r['t4_meas'])}", r["s_meas"] + "×", n(r["o4"]), n(r["c2_dstart_lbusy"]), n(r["c2_dstart_mbusy"])] for r in s3], 0)
fr = table(["IMG", "P", "Frame", "Pack", "FU_instr", "drain", "F_n"], [[f["img"], f["p"], f["frame"], n(f["pack_timed"]), n(f["fu_instr"]), n(f["drain_timed"]), n(f["f_n"])] for f in frames], 0)
var = {i: 100 * (max(v) - min(v)) / min(v) for i in (16, 128) for v in [[S[i, q]["c_sw"] for q in (4, 8, 16)]]}
a = S[128, 8]
single = table(["Version", "C2_dstart", "C2_dstart_drain", "Scalar drain share"],
               [["Blocking `win.start`, unfixed (in paper now)", "19,547", "400,651", "95.1%"], ["Non-blocking `win.start`, unfixed (`26b8400`)", "23,652", "436,508", "94.6%"],
                ["Non-blocking `win.start`, fixed", n(a["c2_dstart"]), n(a["c2_dstart_drain"]), f"{100 * (a['c2_dstart_drain'] - a['c2_dstart']) / a['c2_dstart_drain']:.1f}%"]])

# Table 4
pair = lambda r, k: f"{r[k]}× / {r['old_' + k]}×"
t4 = {i: table(["Kernel", "Mem-Fed vs Scalar `-O3`", "WB+VecFU vs Scalar `-O3`", "Drain-Only vs Mem-Fed", "End-to-End vs Mem-Fed", "[Supp.] Mem-Fed vs SW-Opt", "[Supp.] WB+VecFU vs SW-Opt"],
                [[NAME[k]] + [pair(T[i, k], c) for c in ("mem_vs_naive", "wb_drain_vs_naive", "wb_drain_vs_mem", "wb_e2e_vs_mem")] + [T[i, k]["mem_vs_opt"] + "×", T[i, k]["wb_drain_vs_opt"] + "×"] for k in ORDER]) for i in (16, 128)}


def ratio(i, a_, b_, old=False, gen=False):
    src = (o9 if gen else oc) if old else None
    ks = p.KERN[:3] if gen else p.KERN
    g = (lambda k, x: src[i, k, x][0]) if old else (lambda k, x: d4[i][3 if gen else 0][k, x][0])
    return [g(k, a_) / g(k, b_) for k in ks]


def cw(i, k, x, old=False):
    return (oc[i, k, x][0] if old else d4[i][0][k, x][0]) / d4[i][2]


st = d4[128][1]
fast = ["median", "census", "erode", "gauss"]
both = lambda f, *a_, **k: (f(*a_, old=True, **k), f(*a_, **k))
rows = []
for name, i, a_, b_, g in (("16×16 Drain-Only vs Mem-Fed", 16, "vecfu_mem", "wb_vec_drain", 0), ("16×16 End-to-End vs Mem-Fed", 16, "vecfu_mem", "wb_vec_e2e", 0),
                           ("128×128 scalar drain (`gen_kernels`) vs SW-Naive", 128, "naive", "wb_drain", 1), ("16×16 scalar drain (`gen_kernels`) vs SW-Naive", 16, "naive", "wb_drain", 1),
                           ("128×128 Drain-Only vs Mem-Fed", 128, "vecfu_mem", "wb_vec_drain", 0), ("128×128 End-to-End vs Mem-Fed (also introduction and conclusion)", 128, "vecfu_mem", "wb_vec_e2e", 0)):
    o, w = both(ratio, i, a_, b_, gen=bool(g))
    rows.append([name, rng(o), rng(w)])
rows.append(["128×128 kernels where Mem-Fed loses to scalar", *(f"{sum(x < 1 for x in v)} of 6" for v in both(ratio, 128, "naive", "vecfu_mem"))])
for name, ks, x in (("128×128 Mem-Fed cyc/win, Median/Census/Erosion/Gaussian", fast, "vecfu_mem"), ("128×128 Mem-Fed cyc/win, Canny", ["canny"], "vecfu_mem"), ("128×128 scalar cyc/win, Gaussian", ["gauss"], "naive"),
                    ("128×128 scalar cyc/win, Median", ["median"], "naive"), ("128×128 WB+VecFU drain cyc/win, 4 fastest", fast, "wb_vec_drain"), ("128×128 WB+VecFU drain cyc/win, Sobel", ["sobel"], "wb_vec_drain"), ("128×128 WB+VecFU drain cyc/win, Canny", ["canny"], "wb_vec_drain")):
    v = [[cw(128, k, x, o) for k in ks] for o in (True, False)]
    rows.append([name] + [rng(q, "{:.2f}") if len(q) > 1 else f"{q[0]:.2f}" for q in v])
for name, key in (("128×128 WB+VecFU `lbusy`", "lbusy"), ("128×128 WB+VecFU `mbusy`", "mbusy"), ("128×128 WB+VecFU `lfull` (backpressured cycles)", "lfull")):
    o, w = [obs[128, k][key] for k in p.KERN], [st[k][key] for k in p.KERN]
    rows.append([name] + [n(min(q)) if min(q) == max(q) else f"{n(min(q))}–{n(max(q))}" for q in (o, w)])
pk = [d4[128][0][k, "pack"][0] for k in fast]
sh = [100 * d4[128][0][k, "pack"][0] / d4[128][0][k, "wb_vec_e2e"][0] for k in fast]
rows.append(["128×128 packing cycles, and share of end-to-end on the 4 fastest", "~72k, ~33%", f"{n(min(pk))}–{n(max(pk))}, {min(sh):.1f}–{max(sh):.1f}%"])
prose = table(["Metric", "Old (unfixed RTL)", "New (fixed RTL)"], rows)

cells3 = sum(r["old_s4"] != r["s4"] for r in s3), sum(p.half_up(r["old_t4_unrounded"]) != r["t4_rounded"] for r in s3)
cells4 = [(NAME[k], c) for k in ORDER for c in ("mem_vs_naive", "wb_drain_vs_naive", "wb_drain_vs_mem", "wb_e2e_vs_mem") if T[128, k][c] != T[128, k]["old_" + c]]
import control
ctl = table(["IMG", "P", "T_4 in the paper", "T_4 unfixed (control)", "T_4 fixed", "Fixed minus control", "S_4 control", "S_4 fixed"],
            [[r["img"], r["p"], n(r["paper"]), n(r["unfixed"]), n(r["fixed"]), f"{r['fixed'] - r['unfixed']:+g}", r["s4_unfixed"] + "×", r["s4_fixed"] + "×"] for r in control.rows()], 0)
assert all(r["same"] for r in control.rows())
fill = dict(CONTROL=ctl, T3=t3, T3C=t3c, ISO=iso, FR=fr, VAR16=f"{var[16]:.1f}", VAR128=f"{var[128]:.1f}", SINGLE=single, T4=t4[128], T416=t4[16], PROSE=prose,
            CSWC2=f"{a['c_sw'] / a['c2_dstart']:.1f}", CELLS3S=str(cells3[0]), CELLS3T=str(cells3[1]), CELLS4=str(len(cells4)),
            MAXT=f"{max(abs(100 * (r['t4_unrounded'] / r['old_t4_unrounded'] - 1)) for r in s3):.2f}",
            MAXWB=f"{max(100 * (1 - d4[128][0][k, x][0] / oc[128, k, x][0]) for k in p.KERN for x in ('wb_vec_drain', 'wb_vec_e2e')):.1f}",
            CHECKS=f"{sum(c[1] for c in p.checks)} of {len(p.checks)}", TOOLS=(R / "tool_versions.txt").read_text().strip(),
            GATE=(R / "gate_check.txt").read_text().strip(), C3=git("wt_table3", "log", "--format=%h %s", "26b8400..HEAD"), C4=git("wt_table4", "log", "--format=%h %s", "ccf7e92..HEAD"),
            CM=git("wt_main_fix", "log", "--format=%h %s", "321ca0e..HEAD"))
for c in ("C3", "C4", "CM"):
    fill[c] = "<br>".join("`" + x.split(" ", 1)[0] + "` " + x.split(" ", 1)[1] for x in fill[c].split("\n"))
text = (W / "report_template.md").read_text()
used = set(re.findall(r"\{\{(\w+)\}\}", text))
assert used <= set(fill), used - set(fill)
for k in used:
    text = text.replace("{{" + k + "}}", fill[k])
(R / "rerun_report.md").write_text(text)
(R / "tables_only.md").write_text("\n\n".join([t3, t3c, iso, single, t4[128], prose]) + "\n")
print("cells of Table 3 that change: S_4", cells3[0], "T_4", cells3[1], "| cells of Table 4 that change:", len(cells4)); print("unused:", set(fill) - used)
