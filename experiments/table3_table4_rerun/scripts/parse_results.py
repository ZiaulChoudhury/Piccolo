#!/usr/bin/env python3
"""Parse the raw logs of both experiments, write the CSVs of Section 8, run every
acceptance check of Sections 6.7 and 7.6, and print the tables of Section 9.

    python3 parse_results.py          (from rerun_work/)

New values come from results/logs only. Old values come from piccolo_experiments.md at the
base commits and from Section 6.7 of the brief, and are used for comparison only.
"""
import csv, math, re, subprocess, sys
from pathlib import Path

W = Path(__file__).resolve().parent
R = W / "results"
L3, L4 = R / "logs/table3", R / "logs/table4"
checks, notes = [], []


def check(name, ok, detail=""):
    checks.append((name, bool(ok), detail))


def note(text):
    notes.append(text)


def read(p):
    return p.read_text(errors="replace")


def half_up(x):
    return math.floor(x + 0.5)


def write(name, fields, rows):
    with open(R / name, "w", newline="") as f:
        w = csv.DictWriter(f, fields.split(","), lineterminator="\n")
        w.writeheader()
        w.writerows(rows)


def git_show(ref):
    return subprocess.run(["git", "show", ref], cwd=W, check=True, stdout=subprocess.PIPE,
                          text=True).stdout.split("\n")


# ---- Experiment 1

OLD3 = {  # Section 6.7: C_PREP, C2_dstart, C2_dstart_drain, C_sw, T_4, O_4, S_4, T_4_meas
    (16, 4): (1483, 814, 5989, 8456, 9066.25, 5081, 3.73, 25666),
    (16, 8): (1204, 470, 5643, 8336, 5650.5, 3238.5, 5.90, 24848),
    (16, 16): (1161, 456, 5631, 8360, 5115.75, 2296.75, 6.54, 24597),
    (128, 4): (89412, 44126, 443144, 654292, 707936, 393506, 3.70, 1944773),
    (128, 8): (76170, 23652, 436508, 644241, 420200, 254972.875, 6.13, 1885081),
    (128, 16): (69666, 23504, 436395, 640089, 378759, 186475.4375, 6.76, 1866091)}


def roof(img, p, mode):
    text = read(L3 / f"run_{img}p{p}_{mode}.log")
    m = re.findall(r"ROOF: mode=(\S+) img=(\d+) warm=(\d) cycles=(\d+) golden=(\w+) "
                   r"mkLine=(\d+)/(\d+) mkMerge=(\d+)/(\d+)", text)
    assert len(m) == 1, (img, p, mode, m)
    m = m[0]
    check(f"{img} P={p} {mode}: img, warm=0, golden", (m[1], m[2], m[4]) == (str(img), "0", "PASS"))
    nb = img // p * img * ((p + 7) // 8)
    if mode in ("C_PREP", "C_SW"):
        ok = re.search(rf"ROOF_BEGIN: mode=\S+ .*img={img}\b.*nbeats={nb}\b.*nwin={(img - 2) ** 2}\b", text)
    else:
        ok = f"WindowBuffer: cfg done IMG={img} K=3 P={p} MEMIN={(p + 2) * 8}" in text
    check(f"{img} P={p} {mode}: configuration line", ok)
    return dict(cycles=int(m[3]), lbusy=int(m[5]), lidle=int(m[6]), mbusy=int(m[7]), midle=int(m[8])), text


def c4(text, keys, tag):
    rows = re.findall(r"^C4_F(\d): (.*)$", text, re.M)
    assert [r[0] for r in rows] == ["1", "2", "3", "4"], (tag, rows)
    out = []
    for _, line in rows:
        d = {k: int(re.search(rf"\b{k}=(\d+)", line)[1]) for k in keys}
        if "lbusy" not in d and "mkLine=" in line:
            m = re.search(r"mkLine=(\d+)/(\d+) mkMerge=(\d+)/(\d+)", line)
            d.update(lbusy=int(m[1]), lidle=int(m[2]), mbusy=int(m[3]), midle=int(m[4]))
        out.append(d)
    return out


def table3():
    frames, summary = [], []
    for img in (16, 128):
        for p in (4, 8, 16):
            nstrips, nwin = img // p * img, (img - 2) ** 2
            iso = {m: roof(img, p, m)[0] for m in ("C_PREP", "C2_DSTART", "C2_DSTART_DRAIN", "C_SW")}
            ping, instr = roof(img, p, "C4_PINGPONG")[1], roof(img, p, "C4_INSTR")[1]
            stress = roof(img, p, "C4_STRESS")[1]
            t, i = c4(ping, ["P", "start_occ", "drain"], "ping"), c4(instr, ["FU", "puts", "wins", "fu_xor", "cpu_xor"], "instr")
            meas = int(re.search(r"^C4_MEAS: T_4_meas=(\d+)", ping, re.M)[1])
            g = re.search(r"^C4_GATES: (.*)$", instr, re.M)[1].strip()
            check(f"{img} P={p} C4_INSTR gates 1-5", g == "G1=PASS G2=PASS(WIN_START_STALL) G3=PASS G4=PASS G5=PASS", g)
            gp = re.search(r"^C4_GATES: (.*)$", ping, re.M)[1].strip()
            check(f"{img} P={p} C4_PINGPONG gates 1-3", gp.startswith("G1=PASS G2=PASS(WIN_START_STALL) G3=PASS "), gp)
            check(f"{img} P={p} C4 golden, 4 frames each", all(len(re.findall(rf"^C4_GOLDEN: frame=\d n={nwin} nwin={nwin} golden=PASS", x, re.M)) == 4 for x in (ping, instr)))
            check(f"{img} P={p} puts=NSTRIPS, wins=NWIN, XOR equal", all((f["puts"], f["wins"], f["fu_xor"]) == (nstrips, nwin, f["cpu_xor"]) for f in i),
                  str([(f["puts"], f["wins"]) for f in i]))
            s = [int(x) for x in re.search(r"^GATE3: seqs=(\d+) frames=(\d+) mismatches=(\d+)", stress, re.M).groups()]
            check(f"{img} P={p} stress 32 x 4 frames, no mismatch", s == [32, 128, 0], str(s))
            F = [i[n]["FU"] + t[n]["drain"] / p for n in range(4)]
            P = [x["P"] for x in t]
            t4 = P[0] + sum(max(F[n], P[n + 1]) for n in range(3)) + F[3]
            o4 = sum(min(F[n], P[n + 1]) for n in range(3))
            csw = iso["C_SW"]["cycles"]
            old = OLD3[img, p]
            for n in range(4):
                frames.append(dict(img=img, k=3, p=p, frame=n + 1, pack_timed=P[n], start_occ=t[n]["start_occ"], drain_timed=t[n]["drain"],
                                   drain_div_p=t[n]["drain"] / p, fu_instr=i[n]["FU"], f_n=F[n],
                                   **{k: i[n][k] for k in ("lbusy", "lidle", "mbusy", "midle", "puts", "wins", "fu_xor", "cpu_xor")}))
            for name, new, o in (("C_sw", csw, old[3]), ("C_PREP", iso["C_PREP"]["cycles"], old[0])):
                check(f"{img} P={p} {name} equals the unfixed value", new == o, f"{new}, old {o}")
            c2 = iso["C2_DSTART"]
            summary.append(dict(img=img, k=3, p=p, c_prep=iso["C_PREP"]["cycles"], c2_dstart=c2["cycles"], c2_dstart_lbusy=c2["lbusy"],
                                c2_dstart_lidle=c2["lidle"], c2_dstart_mbusy=c2["mbusy"], c2_dstart_midle=c2["midle"],
                                c2_dstart_drain=iso["C2_DSTART_DRAIN"]["cycles"], c_sw=csw, t4_unrounded=t4, t4_rounded=half_up(t4), o4=o4,
                                s4=f"{4 * csw / t4:.2f}", t4_meas=meas, s_meas=f"{4 * csw / meas:.2f}",
                                **{f"limit_{n + 1}": "pack" if P[n + 1] > F[n] else "work" if F[n] > P[n + 1] else "equal" for n in range(3)},
                                gates_instr=g, stress_seqs=s[0], stress_frames=s[1], stress_mismatches=s[2],
                                old_t4_unrounded=old[4], old_s4=f"{old[6]:.2f}", delta_s4=f"{4 * csw / t4 - 4 * old[3] / old[4]:+.4f}"))
    write("table3_raw_per_frame.csv", "img,k,p,frame,pack_timed,start_occ,drain_timed,drain_div_p,fu_instr,f_n,lbusy,lidle,mbusy,midle,puts,wins,fu_xor,cpu_xor", frames)
    write("table3_summary.csv", "img,k,p,c_prep,c2_dstart,c2_dstart_lbusy,c2_dstart_lidle,c2_dstart_mbusy,c2_dstart_midle,c2_dstart_drain,c_sw,t4_unrounded,t4_rounded,o4,s4,t4_meas,s_meas,limit_1,limit_2,limit_3,gates_instr,stress_seqs,stress_frames,stress_mismatches,old_t4_unrounded,old_s4,delta_s4", summary)
    return frames, summary


# ---- Experiment 2

KERN = ["sobel", "census", "erode", "gauss", "median", "canny"]
IMPL = {"SW-Naive": "naive", "SW-Opt": "opt", "pack": "pack", "VecFU-Mem": "vecfu_mem", "WB-Vec drain": "wb_vec_drain",
        "WB-Vec e2e": "wb_vec_e2e", "WB-drain": "wb_drain", "WB-e2e": "wb_e2e"}
STAT = ["lbusy", "lidle", "lfull", "mbusy", "midle", "mwins", "win_count"]
SUMS = {16: dict(sobel=26126, census=17786, erode=4159, gauss=8587, median=8689, canny=3791),
        128: dict(sobel=2448682, census=1937053, erode=145174, gauss=750874, median=755618, canny=654204)}


def old_section(lines, title):
    """{(img, kernel, impl): (cycles, instret)} and {(img, kernel): counters} of one section."""
    a = next(i for i, x in enumerate(lines) if x.startswith(title))
    b = next((i for i in range(a + 1, len(lines)) if lines[i].startswith("## ")), len(lines))
    img, cyc, stat = None, {}, {}
    for x in lines[a:b]:
        m = re.match(r"### (\d+)×", x)
        if m:
            img = int(m[1])
        c = [y.strip() for y in x.strip("|").split("|")]
        if x.startswith("|") and c[0].lower() in KERN and img:
            if len(c) > 4 and c[1] in IMPL:
                cyc[img, c[0].lower(), IMPL[c[1]]] = (int(c[2]), int(c[3]))
            elif len(c) == 8 and all(v.isdigit() for v in c[1:]):
                stat[img, c[0].lower()] = dict(zip(STAT, map(int, c[1:])))
    return cyc, stat


def kern(path, kernels, impls):
    text = read(path)
    cyc = {(k, i): (int(a), int(b)) for k, i, a, b in re.findall(r"^KERN (\w+) impl (\w+) cyc=(\d+) instret=(\d+)", text, re.M)}
    stat = {k: dict(zip(STAT, map(int, v))) for k, *v in re.findall(r"^KERN (\w+) stat " + " ".join(rf"{s}=(\d+)" for s in STAT), text, re.M)}
    assert set(cyc) == {(k, i) for k in kernels for i in impls}, (path, len(cyc))
    assert set(stat) == set(kernels), (path, set(stat))
    return cyc, stat, text


def table4():
    doc = git_show("ccf7e92:piccolo_experiments.md")
    old_c, _ = old_section(doc, "## 10c")
    _, old_bs = old_section(doc, "## 10b")
    old_9, old_9s = old_section(doc, "## 9.")
    gate = {(k, i): (int(a), int(b)) for k, i, a, b in re.findall(r"^KERN (\w+) impl (\w+) cyc=(\d+) instret=(\d+)", read(R / "logs/gate/veck_mem_16.log"), re.M)}
    raw, stats, summary, genk, data = [], [], [], [], {}
    impls = ["naive", "opt", "vecfu_mem", "pack", "wb_vec_drain", "wb_vec_e2e"]
    for img in (16, 128):
        nwin, nb, beats = (img - 2) ** 2, img * img // 8, (img // 8) * (img - 2)
        cyc, st, text = kern(L4 / f"veck_mem_{img}.log", KERN, impls)
        check(f"vec {img}: PASS line", f"window_poc_vec_kernels: PASS img={img} nwin={nwin}" in text)
        check(f"vec {img}: begin line", re.search(rf"VECK_BEGIN img={img} k=3 p=8 nwin={nwin} nbeats={nb}\b", text))
        for k in KERN:
            m = re.search(rf"^KERN {k} GOLDEN PASS checksum=(\d+)", text, re.M)
            check(f"vec {img} {k}: GOLDEN PASS, checksum, verify PASS", m and int(m[1]) == SUMS[img][k] and f"KERN {k} verify PASS" in text)
            check(f"vec {img} {k}: mwins, win_count", (st[k]["mwins"], st[k]["win_count"]) == (beats, nwin))
            for i in ("naive", "vecfu_mem"):
                o = old_c[img, k, i]
                check(f"vec {img} {k} {i} equals the unfixed value", cyc[k, i] == o, f"{cyc[k, i]}, old {o}")
            if img == 16:
                for i in ("opt", "pack"):
                    check(f"vec 16 {k} {i} equals the unfixed gate run", cyc[k, i] == gate[k, i], f"{cyc[k, i]}, gate {gate[k, i]}")
            for i in impls:
                c, n = cyc[k, i]
                raw.append(dict(img=img, k=3, p=8, nwin=nwin, kernel=k, impl=i, cycles=c, instret=n, cpi=f"{c / n:.3f}", cyc_win_exact=f"{c / nwin:.2f}"))
            stats.append(dict(img=img, k=3, p=8, kernel=k, **st[k], golden_pass=int(bool(m))))
            r = lambda a, b, d=cyc: d[k, a][0] / d[k, b][0]
            o = {(k, i): old_c[img, k, i] for i in ("naive", "vecfu_mem", "wb_vec_drain", "wb_vec_e2e")}
            row = dict(img=img, kernel=k, mem_vs_naive=r("naive", "vecfu_mem"), wb_drain_vs_naive=r("naive", "wb_vec_drain"), wb_drain_vs_mem=r("vecfu_mem", "wb_vec_drain"),
                       wb_e2e_vs_mem=r("vecfu_mem", "wb_vec_e2e"), mem_vs_opt=r("opt", "vecfu_mem"), wb_drain_vs_opt=r("opt", "wb_vec_drain"),
                       wb_e2e_vs_naive=r("naive", "wb_vec_e2e"), wb_e2e_vs_opt=r("opt", "wb_vec_e2e"), pack_share_pct=100 * r("pack", "wb_vec_e2e"),
                       old_mem_vs_naive=r("naive", "vecfu_mem", o), old_wb_drain_vs_naive=r("naive", "wb_vec_drain", o),
                       old_wb_drain_vs_mem=r("vecfu_mem", "wb_vec_drain", o), old_wb_e2e_vs_mem=r("vecfu_mem", "wb_vec_e2e", o))
            summary.append({a: (f"{b:.2f}" if isinstance(b, float) else b) for a, b in row.items()})
        data[img] = (cyc, st, nwin)
        gi = ["naive", "opt", "pack", "wb_drain", "wb_e2e"]
        gc, gs, text = kern(L4 / f"genk_{img}.log", KERN[:3], gi)
        check(f"gen {img}: PASS line", f"window_poc_gen_kernels: PASS img={img} nwin={nwin}" in text)
        for k in KERN[:3]:
            check(f"gen {img} {k}: verify PASS", f"KERN {k} verify PASS" in text)
            check(f"gen {img} {k}: mwins, win_count", (gs[k]["mwins"], gs[k]["win_count"]) == (beats, nwin))
            for i in ("naive", "opt", "pack"):
                o = old_9[img, k, i]
                check(f"gen {img} {k} {i} equals Section 9", gc[k, i] == o, f"{gc[k, i]}, old {o}")
            for i in gi:
                c, n = gc[k, i]
                d = dict(img=img, kernel=k, impl=i, cycles=c, instret=n, cpi=f"{c / n:.3f}", cyc_win_exact=f"{c / nwin:.2f}")
                if i == "wb_drain":
                    d.update(vs_naive=f"{gc[k, 'naive'][0] / c:.2f}", vs_opt=f"{gc[k, 'opt'][0] / c:.2f}", **gs[k])
                genk.append(d)
        data[img] += (gc, gs)
    write("table4_vec_raw.csv", "img,k,p,nwin,kernel,impl,cycles,instret,cpi,cyc_win_exact", raw)
    write("table4_vec_stat.csv", "img,k,p,kernel,lbusy,lidle,lfull,mbusy,midle,mwins,win_count,golden_pass", stats)
    write("table4_summary.csv", "img,kernel,mem_vs_naive,wb_drain_vs_naive,wb_drain_vs_mem,wb_e2e_vs_mem,mem_vs_opt,wb_drain_vs_opt,wb_e2e_vs_naive,wb_e2e_vs_opt,pack_share_pct,old_mem_vs_naive,old_wb_drain_vs_naive,old_wb_drain_vs_mem,old_wb_e2e_vs_mem", summary)
    write("table4_scalar_drain_genk.csv", "img,kernel,impl,cycles,instret,cpi,cyc_win_exact,vs_naive,vs_opt,lbusy,lidle,lfull,mbusy,midle,mwins,win_count", genk)
    return data, summary, old_c, old_bs, old_9, old_9s


def main():
    out = {}
    if "4" not in sys.argv[1:]:
        out["3"] = table3()
    if "3" not in sys.argv[1:]:
        out["4"] = table4()
    bad = [c for c in checks if not c[1]]
    text = "\n".join(f"{'PASS' if ok else 'FAIL'}  {n}" + (f"   [{d}]" if d and not ok else "") for n, ok, d in checks)
    (R / "acceptance_checks.txt").write_text(text + f"\n\n{len(checks) - len(bad)} of {len(checks)} checks pass\n")
    print(f"{len(checks) - len(bad)} of {len(checks)} checks pass")
    for n, _, d in bad:
        print("  FAIL", n, d)
    return out


if __name__ == "__main__":
    main()
