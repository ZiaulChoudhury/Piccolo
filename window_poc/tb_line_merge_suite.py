#!/usr/bin/env python3
"""Suite driver and software reference for run_tb_line_merge.sh.

Every value written to the CSV is read from RTL simulation output (or is a
ratio of two such values). Expected geometry here is used only for checking.
"""
from __future__ import annotations

import argparse
import csv
import os
import re
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

WP = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(WP))
import gen_lb_snapshot as gen  # noqa: E402

OUT = WP / "tb_line_merge_ii"
BUILD = OUT / "build_dir"
DESIGNS = ("baseline", "fixed")

FIELDS = ["W", "H", "K", "P", "in_offered", "in_accepted", "T_total", "T_active",
          "T_warmup", "T_fill", "T_lat", "T_refill", "T_other", "II_min", "II_max",
          "II_sum", "II_n", "refill_first", "refill_max", "wins", "peak_wins", "line_busy", "line_idle",
          "merge_busy", "merge_idle", "T_tail", "t_start", "t_last_in", "t_first_out", "t_end"]
COLUMNS = (["design", "group", "W", "H", "K", "P", "mode", "fill_sweeps",
            "T_total", "T_active", "efficiency", "T_warmup", "T_fill", "T_lat",
            "T_refill", "T_other", "II", "II_min", "II_max", "refill_first", "refill_max",
            "in_offered", "in_accepted"] + FIELDS[FIELDS.index("wins"):]
           + ["mismatches", "status"])


def suite():
    """(group, W, H, K, P); points shared by several sweeps run once."""
    cfgs = {}

    def add(g, w, h, k, p):
        cfgs.setdefault((w, h, k, p), []).append(g)

    for k in (3, 5):
        for p in (1, 2, 4, 8, 16):
            add("P", 128, 128, k, p)
    sizes = [(n, n) for n in (13, 14, 16, 32, 64, 128, 224, 256, 512)] + [(640, 480)]
    for k in (3, 5):
        for w, h in sizes:
            add("size", w, h, k, 8)
    for h in (128, 129, 130, 132, 135):
        add("rem", 128, h, 3, 8)
    return cfgs


def pix(r, c):
    a = (r << 4) + (r << 1) + r + (r >> 3)
    b = (c << 3) + (c << 1) + c + (c >> 5)
    return (a ^ (b + (r << 2))) & 0xFF


def check_dump(path, w, h, k, p):
    """Compare every window with the reference. Returns (checked, mismatches)."""
    img = [bytes(pix(r, c) for c in range(w)) for r in range(h)]
    # colwin[c][r] = pixels (r..r+k-1, c)
    cols = [bytes(img[r][c] for r in range(h)) for c in range(w)]
    # Lowest bytes hold the rightmost column.
    ref = {c: [b"".join(cols[c + k - 1 - j][r:r + k] for j in range(k)) for r in range(h - k + 1)]
           for c in range(w - k + 1)}
    n = k * k
    ncol = w - k + 1
    bands = -(-h // p) - (0 if p >= k else -(-(k - 1) // p))
    lines = path.read_text().split()
    mism = abs(len(lines) - bands * ncol)
    checked, row = 0, 0
    for b in range(bands):
        lanes = p - k + 1 if (b == 0 and p >= k) else p
        lanes = min(lanes, h - k + 1 - row)
        for c in range(ncol):
            i = b * ncol + c
            if i >= len(lines):
                break
            data = int(lines[i], 16).to_bytes(n * p, "little")
            r = ref[c]
            for j in range(lanes):
                checked += 1
                if data[j * n:(j + 1) * n] != r[row + j]:
                    mism += 1
        row += lanes
    if row != h - k + 1:
        mism += 1
    return checked, mism


def sh(cmd, cwd, log):
    r = subprocess.run(cmd, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    log.append(r.stdout)
    return r.returncode == 0, r.stdout


def build(d, sched=False):
    flags = ["-show-schedule", "-info-dir", str(d)] if sched else []
    common = ["-bdir", str(d), "-simdir", str(d), "-p", f"{WP}:%/Libraries"]
    log = []
    ok, _ = sh(["bsc", "-sim", "-u", "-g", "mkTbLineMerge", "-no-warn-action-shadowing", *flags,
                *common, "-cpp", "-Xcpp", f"-I{d}", str(WP / "TbLineMerge.bsv")], d, log)
    if ok and not sched:
        ok, _ = sh(["bsc", "-sim", "-e", "mkTbLineMerge", "-o", "exe_sim", *common], d, log)
    return ok, "".join(log)


def generate(d, design, w, h, k, p):
    shutil.rmtree(d, ignore_errors=True)
    subprocess.run([sys.executable, str(WP / "gen_lb_snapshot.py"), str(w), str(k), str(p),
                    "--height", str(h), "--tb", design, "--out", str(d)],
                   check=True, stdout=subprocess.DEVNULL)


def run_one(job):
    design, group, (w, h, k, p) = job
    cfg = gen.tb_config(w, h, k, p)
    tag = f"{design}_{w}x{h}_k{k}_p{p}"
    d = BUILD / tag
    generate(d, design, w, h, k, p)
    row = dict(design=design, group=group, W=w, H=h, K=k, P=p,
               mode="P<K" if p < k else "P>=K", fill_sweeps=cfg["fill"])
    ok, log = build(d)
    text = ""
    if ok:
        ok, text = sh(["./exe_sim"], d, [])
        text = "".join(l + "\n" for l in text.splitlines() if l.startswith("TB_"))
    m = re.search(r"TB_RESULT (.*)", text)
    if not (ok and m):
        (OUT / "logs" / f"{tag}.txt").write_text((text or log))
        row["status"] = "FAIL"
        print(f"FAIL {tag}", flush=True)
        return row
    v = {a: int(b) for a, b in (kv.split("=") for kv in m.group(1).split())}
    checked, mism = check_dump(d / "dump.txt", w, h, k, p)
    good = (v["rtl_ok"] == 1 and mism == 0 and checked == v["wins"]
            and v["T_total"] == v["T_active"] + v["T_warmup"] + v["T_refill"] + v["T_other"])
    status = "PASS" if good else "FAIL"
    (OUT / "logs" / f"{tag}.txt").write_text(
        f"design={design}\n{text}REF_CHECK checked={checked} mismatches={mism} {status}\n")
    row.update({f: v[f] for f in FIELDS if f in COLUMNS})
    row.update(efficiency=f"{v['T_active'] / v['T_total']:.6f}",
               II=f"{v['II_sum'] / v['II_n']:.3f}".rstrip("0").rstrip("."),
               mismatches=mism, status=status)
    print(f"{status} {tag:28s} T_total={v['T_total']} T_active={v['T_active']} "
          f"II={v['II_min']}..{v['II_max']} other={v['T_other']}", flush=True)
    shutil.rmtree(d, ignore_errors=True)
    return row


RELATIONS = (
    ("mkMerge", "merger.bsv", [("_Load", "_Load2"), ("_Load2", "_activate2"),
                               ("_activate2", "_activate11_emit")]),
    ("mkLine", "linebuffer.bsv", [("load_steady_state", "load_steady_state_overlap_enq"),
                                  ("load_when_P_more_K", "load_when_P_more_K_store_overlap")]),
)


def dump_schedules():
    for design in DESIGNS:
        for k, p in ((3, 8), (5, 4)):
            d = BUILD / f"sched_{design}"
            generate(d, design, 128, 128, k, p)
            ok, log = build(d, sched=True)
            if not ok:
                sys.exit(log)
            parts = re.findall(r"^Warning: [^\n]*G0010.*?(?=\n(?:Warning|Schedule|Elaborated))", log, re.S | re.M)
            for mod, src, pairs in RELATIONS:
                rel = [x for a, b in pairs for x in ("-show-rule-rel", "RL_" + a, "RL_" + b)]
                _, out = sh(["bsc", "-sim", "-g", mod, "-no-warn-action-shadowing", *rel,
                             "-bdir", str(d), "-simdir", str(d), "-p", "%/Libraries",
                             "-cpp", "-Xcpp", f"-I{d}", str(d / src)], d, [])
                parts.append(f"=== {mod} rule relations ===\n" + out)
            for mod in ("mkMerge", "mkLine", "mkBarrelL", "mkBarrelR", "mkTbLineMerge"):
                s = (d / f"{mod}.sched").read_text()
                parts.append(f"=== {mod} ===\n" + s[s.index("Rule schedule"):])
            (OUT / "sched" / f"{design}_k{k}_p{p}.txt").write_text(
                "\n".join(parts).replace(str(d) + "/", "").replace(str(d), "."))
            shutil.rmtree(d)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("cfg", nargs="*", type=int, help="optional single run: W H K P")
    ap.add_argument("-j", type=int, default=max(1, (os.cpu_count() or 2) - 1))
    a = ap.parse_args()
    cfgs = {tuple(a.cfg): ["single"]} if a.cfg else suite()
    global OUT, BUILD
    if a.cfg:
        OUT = OUT / "single"
        BUILD = OUT / "build_dir"
    for s in ("logs", "sched"):
        shutil.rmtree(OUT / s, ignore_errors=True)
        (OUT / s).mkdir(parents=True)
    BUILD.mkdir(parents=True, exist_ok=True)

    jobs, skipped = [], []
    for cfg, groups in cfgs.items():
        w, h, k, p = cfg
        try:
            gen.tb_config(w, h, k, p)
        except gen.Unsupported as e:
            skipped.append(dict(group="+".join(groups), W=w, H=h, K=k, P=p, reason=str(e)))
            print(f"SKIP {w}x{h} k{k} p{p}: {e}")
            continue
        jobs += [(dsg, "+".join(groups), cfg) for dsg in DESIGNS]
    with (OUT / "skipped.csv").open("w", newline="") as f:
        wr = csv.DictWriter(f, ["group", "W", "H", "K", "P", "reason"], lineterminator="\n")
        wr.writeheader()
        wr.writerows(skipped)

    if not a.cfg:
        dump_schedules()
    with ThreadPoolExecutor(a.j) as ex:
        rows = list(ex.map(run_one, jobs))
    with (OUT / "results.csv").open("w", newline="") as f:
        wr = csv.DictWriter(f, COLUMNS, lineterminator="\n")
        wr.writeheader()
        wr.writerows(rows)
    shutil.rmtree(BUILD, ignore_errors=True)
    bad = sum(r["status"] != "PASS" for r in rows)
    print(f"{len(rows) - bad}/{len(rows)} PASS, {len(skipped)} skipped -> {OUT / 'results.csv'}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
