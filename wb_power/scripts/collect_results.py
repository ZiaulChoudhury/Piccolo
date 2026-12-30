#!/usr/bin/env python3
"""Read all Vivado reports under wb_power/builds, write results.csv, and fill the tables of
REPORT.md from report_template.md. Values come from the reports; the rest is arithmetic.
usage: collect_results.py          (from the repository root)"""
import csv, re, sys
from pathlib import Path

W = Path("wb_power")
B = W / "builds"
BASE = {"stock": (11982, 6202, 2, 1.484), "fixed": (17777, 20892, 6, 1.846), "reconf": (18509, 20911, 6, 1.846)}  # Section 1.4
MAIN = ["stock", "reconf", "fixed"]
SWEEP = ["reconf", "reconf_p24", "reconf_p32"]
rows = []


def add(build, method, quantity, value, unit):
    rows.append([build, method, quantity, value, unit])


def num(text, pattern):
    m = re.search(pattern, text, re.M)
    assert m, pattern
    return float(m[1])


def cell(text, name):
    """First number of the table row called name."""
    return num(text, rf"^\|\s*{re.escape(name)}\s*\|\s*<?([\d.]+)")


def timing(path):
    lines = path.read_text().splitlines()
    i = next(n for n, x in enumerate(lines) if x.split()[:1] == ["WNS(ns)"])
    v = lines[i + 2].split()
    return dict(WNS=float(v[0]), TNS=float(v[1]), WHS=float(v[4]), THS=float(v[5]))


def area(path):
    t = path.read_text()
    return dict(LUT=int(cell(t, "CLB LUTs*") if "CLB LUTs*" in t else cell(t, "CLB LUTs")), FF=int(cell(t, "CLB Registers")),
                BRAM36=int(cell(t, "RAMB36/FIFO*")), BRAM18=int(cell(t, "RAMB18")), URAM=int(cell(t, "URAM")), DSP=int(cell(t, "DSPs")))


def hier_bram(path):
    """RAMB36 of px and rows for the three buffer instances in the post-route report."""
    out, head = {}, None
    for line in path.read_text().splitlines():
        c = [x.strip() for x in line.strip("|").split("|")]
        if c[0] == "Instance":
            head = c
        elif head and len(c) == len(head) and c[0] in ("stage2_wbuf", "px", "mx"):
            out[c[0]] = {k: int(c[head.index(k)]) for k in ("Total LUTs", "FFs", "RAMB36", "URAM")}
    return out


def mw(x):
    return round(x * 1000)


def power(path):
    t = path.read_text()
    p = {k: mw(cell(t, v)) for k, v in dict(total="Total On-Chip Power (W)", dynamic="Dynamic (W)", static="Device Static (W)").items()}
    p.update({k: mw(cell(t, v)) for k, v in dict(clocks="Clocks", signals="Signals", logic="CLB Logic", bram="Block RAM", dsp="DSPs").items()})
    p["junction_C"] = cell(t, "Junction Temperature (C)")
    p["ambient_C"] = cell(t, "Ambient Temp (C)")
    p["confidence"] = re.search(r"^\| Confidence Level\s*\|\s*(\w+)", t, re.M)[1]
    m = re.search(r"^\| Design Nets Matched\s*\|\s*[\d.<]+%\s*\((\d+)/(\d+)\)", t, re.M)
    p["matched"] = (int(m[1]), int(m[2])) if m else None
    assert re.search(r"^\| CLK\s*\| CLK\s*\|\s*10\.0 \|", t, re.M), f"{path}: CLK is not 10 ns"
    h, stack = {}, []
    body = t[t.rindex("3.1 By Hierarchy"):]
    for m in re.finditer(r"^\| ( *)(\S+)\s*\|\s*(<?)([\d.]+) \|$", body, re.M):
        depth = len(m[1]) // 2
        stack = stack[:depth] + [m[2]]
        h["/".join(stack)] = mw(float(m[4]))
    p["hier"] = h
    core, wb = h["mkCore"], h.get("mkCore/cpu/stage2_wbuf", 0)
    px, mx = h.get("mkCore/cpu/stage2_wbuf/px", 0), h.get("mkCore/cpu/stage2_wbuf/mx", 0)
    p["parts"] = {"Line buffer": px, "Merge unit": mx, "Wrapper": wb - px - mx, "Rest of core": core - wb, "Total": core}
    p["wbuf"] = wb
    return p


def table(head, body, left=1):
    return "\n".join(["| " + " | ".join(head) + " |", "|" + "---|" * left + "---:|" * (len(head) - left)]
                     + ["| " + " | ".join(str(c) for c in r) + " |" for r in body])


NAME = {"stock": "stock", "reconf": "reconf", "fixed": "fixed"}
route, vec, saif, n_cyc = {}, {}, {}, {}
for b in MAIN + SWEEP[1:]:
    r = B / b / "reports"
    if not (r / "post_route_utilization.rpt").exists():
        continue
    a, t = area(r / "post_route_utilization.rpt"), timing(r / "timing_summary.rpt")
    sa, st = area(r / "synth_utilization.rpt"), timing(r / "synth_timing_summary.rpt")
    errors = num((r / "route_status.rpt").read_text(), r"nets with routing errors\D*(\d+)")
    route[b] = dict(a, **t, errors=int(errors), hier=hier_bram(r / "utilization_hier.rpt"), synth=(sa["LUT"], sa["FF"], sa["BRAM36"], st["WNS"]))
    for k in ("LUT", "FF", "BRAM36", "BRAM18", "URAM", "DSP"):
        add(b, "route", k, a[k], "")
    for k in ("WNS", "TNS", "WHS", "THS"):
        add(b, "route", k, t[k], "ns")
    add(b, "route", "nets_with_routing_errors", int(errors), "")
    for k, v in zip(("LUT", "FF", "BRAM36"), route[b]["synth"]):
        add(b, "synth", k, v, "")
    add(b, "synth", "WNS", st["WNS"], "ns")
    for method, store, f in (("vectorless", vec, "power_vectorless.rpt"), ("saif", saif, "power_saif.rpt")):
        if not (r / f).exists():
            continue
        p = store[b] = power(r / f)
        for k in ("total", "static", "dynamic", "clocks", "signals", "logic", "bram", "dsp"):
            add(b, method, k, p[k], "mW")
        for k, v in p["parts"].items():
            add(b, method, "part: " + k, v, "mW")
        add(b, method, "part: stage2_wbuf", p["wbuf"], "mW")
        add(b, method, "junction", p["junction_C"], "C")
        add(b, method, "ambient", p["ambient_C"], "C")
        add(b, method, "confidence", p["confidence"], "")
        if p["matched"]:
            add(b, method, "saif_nets_matched", p["matched"][0], "nets")
            add(b, method, "saif_nets", p["matched"][1], "nets")

WIN = 1860
energy = {}
for b in ("stock", "reconf"):
    if b not in saif:
        continue
    n = int(re.search(r"N=(\d+)", (B / b / "reports" / "end.txt").read_text())[1])
    log = (B / b / "reports" / "sim.log").read_text()
    m = re.search(r"POWER PASS W=64 H=32 windows=(\d+) checksum=4207105645 cycles=(\d+)", log)
    assert m and int(m[1]) == WIN, b
    us = n * 0.01
    e = energy[b] = dict(cycles=n, us=us, dyn_nJ=saif[b]["dynamic"] * us, tot_nJ=saif[b]["total"] * us, wb_nJ=saif[b]["wbuf"] * us)
    for k in ("dyn", "tot", "wb"):
        e[k + "_pJ"] = 1000 * e[k + "_nJ"] / WIN
    add(b, "saif", "cycles", n, "cycles")
    add(b, "saif", "frame_time", f"{us:.2f}", "us")
    for k, q in (("dyn", "dynamic"), ("tot", "total"), ("wb", "stage2_wbuf")):
        add(b, "saif", f"energy_per_frame_{q}", f"{e[k + '_nJ']:.0f}", "nJ")
        add(b, "saif", f"energy_per_window_{q}", f"{e[k + '_pJ']:.0f}", "pJ")

with open(W / "results.csv", "w", newline="") as f:
    w = csv.writer(f, lineterminator="\n")
    w.writerow(["build", "method", "quantity", "value", "unit"])
    w.writerows(rows)
print(f"results.csv: {len(rows)} values; routed {sorted(route)}, vectorless {sorted(vec)}, saif {sorted(saif)}")


# ---- tables
def pct(a, b):
    return f"{100 * (a - b) / b:+.1f}%"


T = {}
main = [b for b in MAIN if b in route]
T["A"] = table(["Build", "LUT", "FF", "BRAM36", "URAM", "WNS (ns)", "TNS (ns)", "WHS (ns)", "Timing met"],
               [[b, f"{route[b]['LUT']:,}", f"{route[b]['FF']:,}", route[b]["BRAM36"], route[b]["URAM"], f"{route[b]['WNS']:.3f}", f"{route[b]['TNS']:.3f}", f"{route[b]['WHS']:.3f}",
                 "yes" if min(route[b]["WNS"], route[b]["WHS"]) >= 0 else "no"] for b in main])
T["BASE"] = table(["Build", "LUT", "FF", "BRAM36", "WNS (ns)", "Same as `wb_reconf`"],
                  [[b, *(f"{x:,}" for x in route[b]["synth"][:3]), f"{route[b]['synth'][3]:.3f}", "yes" if route[b]["synth"] == BASE[b] else f"no: {BASE[b]}"] for b in main])
T["B"] = table(["Build", "Total", "Static", "Dynamic", "Clocks", "Signals", "Logic", "BRAM", "DSP", "Confidence"],
               [[b] + [f"{vec[b][k]:,}" for k in ("total", "static", "dynamic", "clocks", "signals", "logic", "bram", "dsp")] + [vec[b]["confidence"]] for b in main if b in vec])


def show(v, b, part):
    if b == "stock" and part in ("Line buffer", "Merge unit", "Wrapper"):
        return "–"
    return "<1" if v == 0 else v


def parts(store, builds, heads):
    return table(["Part", *heads], [[q] + [show(store[b]["parts"][q], b, q) for b in builds] for q in ("Line buffer", "Merge unit", "Wrapper", "Rest of core", "Total")])


if all(b in vec for b in MAIN):
    T["C"] = parts(vec, MAIN, ["Stock", "Reconf", "Fixed"])
    T["VCOMP"] = table(["Comparison", "Dynamic (mW)", "Dynamic (%)", "Total (mW)", "Total (%)"],
                       [[f"{a} − {b}", f"{vec[a]['dynamic'] - vec[b]['dynamic']:+}", pct(vec[a]["dynamic"], vec[b]["dynamic"]), f"{vec[a]['total'] - vec[b]['total']:+}", pct(vec[a]["total"], vec[b]["total"])]
                        for a, b in (("reconf", "stock"), ("fixed", "stock"), ("reconf", "fixed"))])
if len(energy) == 2:
    R = [("stock", "stock software"), ("reconf", "reconf window buffer")]
    T["D"] = table(["Run", "Total (mW)", "Static (mW)", "Dynamic (mW)", "Confidence", "SAIF coverage (%)"],
                   [[n, f"{saif[b]['total']:,}", f"{saif[b]['static']:,}", saif[b]["dynamic"], saif[b]["confidence"], f"{100 * saif[b]['matched'][0] / saif[b]['matched'][1]:.1f}"] for b, n in R])
    T["DTYPE"] = table(["Run", "Clocks", "Signals", "Logic", "BRAM", "DSP"], [[n] + [saif[b][k] for k in ("clocks", "signals", "logic", "bram", "dsp")] for b, n in R])
    T["E"] = parts(saif, ["stock", "reconf"], ["Stock software", "Reconf window buffer"])
    T["F"] = table(["Run", "Cycles", "Frame time (µs)", "Dynamic energy/frame (nJ)", "Dynamic energy/window (pJ)", "Total energy/frame (nJ)", "Total energy/window (pJ)"],
                   [[n, f"{energy[b]['cycles']:,}", f"{energy[b]['us']:.2f}"] + [f"{energy[b][k]:,.0f}" for k in ("dyn_nJ", "dyn_pJ", "tot_nJ", "tot_pJ")] for b, n in R])
    s, q = energy["stock"], energy["reconf"]
    d = lambda k, f="{:+,.0f}": [f"{s[k]:,.0f}", f"{q[k]:,.0f}", f.format(q[k] - s[k]), pct(q[k], s[k])]
    T["ACOMP"] = table(["Quantity", "stock software", "reconf window buffer", "Difference", "%"],
                       [["Dynamic power (mW)", saif["stock"]["dynamic"], saif["reconf"]["dynamic"], f"{saif['reconf']['dynamic'] - saif['stock']['dynamic']:+}", pct(saif["reconf"]["dynamic"], saif["stock"]["dynamic"])],
                        ["Cycles per frame", *d("cycles")], ["Dynamic energy per frame (nJ)", *d("dyn_nJ")], ["Dynamic energy per window (pJ)", *d("dyn_pJ")],
                        ["Total energy per frame (nJ)", *d("tot_nJ")], ["Total energy per window (pJ)", *d("tot_pJ")]])
    T["WBE"] = f"{q['wb_nJ']:,.0f} nJ per frame, {q['wb_pJ']:,.0f} pJ per window"
    hs, hr = saif["stock"]["hier"], saif["reconf"]["hier"]
    keys = [k for k in dict.fromkeys(list(hr) + list(hs)) if k.count("/") >= 1]
    T["HIER"] = table(["Instance", "stock software", "reconf window buffer"], [["`" + k[7:] + "`", hs.get(k, "–"), hr.get(k, "–")] for k in keys])
share = [[f"{m}, {b}", st[b]["wbuf"], st[b]["parts"]["Total"], f"{100 * st[b]['wbuf'] / st[b]['parts']['Total']:.0f}%"] for m, st in (("Vectorless", vec), ("Activity-based", saif)) for b in ("reconf", "fixed") if b in st]
T["SHARE"] = table(["Case", "`stage2_wbuf` (mW)", "`mkCore` (mW)", "Share"], share)
T["G"] = table(["P", "LUT", "FF", "BRAM36", "WNS (ns)", "Total (mW)", "Dynamic (mW)", "Window buffer (mW)", "Dynamic minus stock (mW)"],
               [[p, f"{route[b]['LUT']:,}", f"{route[b]['FF']:,}", route[b]["BRAM36"], f"{route[b]['WNS']:.3f}", f"{vec[b]['total']:,}", vec[b]["dynamic"], vec[b]["wbuf"], vec[b]["dynamic"] - vec["stock"]["dynamic"]]
                for p, b in zip((16, 24, 32), SWEEP) if b in vec])
T["GPART"] = parts(vec, [b for b in SWEEP if b in vec], ["P = " + str(p) for p, b in zip((16, 24, 32), SWEEP) if b in vec])

tpl = W / "scripts" / "report_template.md"
if tpl.exists() and "--tables" not in sys.argv:
    text = tpl.read_text()
    for k in set(re.findall(r"\{\{(\w+)\}\}", text)):
        text = text.replace("{{" + k + "}}", T.get(k, "Not finished."))
    (W / "REPORT.md").write_text(text)
    print("REPORT.md written")
else:
    for k, v in T.items():
        print(f"\n[{k}]\n{v}")
