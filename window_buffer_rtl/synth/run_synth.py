#!/usr/bin/env python3
"""Synthesize generated folders and tabulate the mkCore row.

    python3.11 synth/run_synth.py 3_8 9_8 9_8_fixed [-j N]     (default: all)
    python3.11 synth/run_synth.py --parse-only

Vivado must be in PATH. Reports are copied into each generated folder and the
table is written to reports/synth_results.csv. All values are for the mkCore
instance, so the mkHardware source and reduction logic are excluded.
"""
import argparse
import csv
import os
import shutil
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GEN = ROOT / "generated"
CSV = ROOT / "reports" / "synth_results.csv"
PART = "xcvu9p-flga2104-2L-e"
FIELDS = ["K", "P", "mode", "LUT", "LUTRAM", "SRL", "FF", "RAMB36", "RAMB18", "DSP",
          "mkLine_LUT", "mkLine_FF", "mkMerge_LUT", "mkMerge_FF", "window_bits",
          "mkMerge_FF_minus_window_bits"]
COLS = {"LUT": "Total LUTs", "LUTRAM": "LUTRAMs", "SRL": "SRLs", "FF": "FFs",
        "RAMB36": "RAMB36", "RAMB18": "RAMB18", "DSP": "DSP Blocks"}


def order(tag):
    t = tag.split("_")
    return int(t[0]), int(t[1]), len(t)


def hier(path):
    """{module: {column: value}} from a hierarchical utilization report."""
    head, rows = None, {}
    for line in path.read_text().splitlines():
        if not line.startswith("|"):
            continue
        cells = [c.strip() for c in line.strip("|").split("|")]
        if cells[0] == "Instance":
            head = cells
        elif head and len(cells) == len(head):
            r = dict(zip(head, cells))
            if r["Module"] in ("mkCore", "mkLine", "mkMerge") and not r["Instance"].startswith("("):
                rows[r["Module"]] = r
    return rows


def row(tag):
    d = GEN / tag
    man = dict(x.split("=", 1) for x in (d / "manifest.txt").read_text().split())
    h = hier(d / "utilization_hier.rpt")
    if set(h) != {"mkCore", "mkLine", "mkMerge"}:
        raise RuntimeError(f"{tag}: hierarchy not preserved, found {sorted(h)}")
    r = {"K": man["K_MAX"], "P": man["P_MAX"], "mode": man["mode"]}
    r.update({n: int(h["mkCore"][c]) for n, c in COLS.items()})
    for m in ("mkLine", "mkMerge"):
        r[f"{m}_LUT"], r[f"{m}_FF"] = int(h[m]["Total LUTs"]), int(h[m]["FFs"])
    r["window_bits"] = int(man["window_register_bits"])
    r["mkMerge_FF_minus_window_bits"] = r["mkMerge_FF"] - r["window_bits"]
    return r


def synth(tag):
    work = ROOT / "build" / "synth" / tag
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)
    for f in ("utilization.rpt", "utilization_hier.rpt", "timing_synth.rpt"):
        (GEN / tag / f).unlink(missing_ok=True)
    t = time.time()
    with (work / "stdout.log").open("w") as log:
        rc = subprocess.run(["vivado", "-mode", "batch", "-source", str(ROOT / "synth" / "run_synth.tcl"),
                             "-tclargs", str(GEN / tag), PART], cwd=work, stdout=log,
                            stderr=subprocess.STDOUT).returncode
    text = (work / "stdout.log").read_text()
    if rc or "SYNTH_DONE" not in text:
        err = [x for x in text.splitlines() if x.startswith("ERROR")]
        return tag, f"FAIL {tag}: " + (err[0] if err else f"exit code {rc}")
    for f in ("utilization.rpt", "utilization_hier.rpt", "timing_synth.rpt"):
        shutil.copyfile(work / f, GEN / tag / f)
    try:
        r = row(tag)
    except RuntimeError as e:
        return tag, f"FAIL {e}"
    return tag, (f"PASS {tag} {time.time() - t:.0f}s LUT={r['LUT']} LUTRAM={r['LUTRAM']} SRL={r['SRL']} "
                 f"FF={r['FF']} RAMB36={r['RAMB36']} RAMB18={r['RAMB18']} "
                 f"mkMerge_FF={r['mkMerge_FF']} window_bits={r['window_bits']}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("tags", nargs="*")
    ap.add_argument("-j", type=int, default=1)
    ap.add_argument("--parse-only", action="store_true")
    a = ap.parse_args()
    every = sorted((d.name for d in GEN.iterdir() if (d / "manifest.txt").exists()), key=order)
    failed = 0
    if not a.parse_only:
        env = shutil.which("vivado")
        if not env:
            sys.exit("vivado is not in PATH")
        with ThreadPoolExecutor(a.j) as ex:
            for _, msg in ex.map(synth, a.tags or every):
                print(msg, flush=True)
                failed += msg.startswith("FAIL")
    rows = [row(t) for t in every if (GEN / t / "utilization_hier.rpt").exists()]
    with CSV.open("w", newline="") as f:
        w = csv.DictWriter(f, FIELDS, lineterminator="\n")
        w.writeheader()
        w.writerows(rows)
    print(f"{len(rows)} rows in {CSV.relative_to(ROOT)}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
