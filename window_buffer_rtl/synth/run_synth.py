#!/usr/bin/env python3
"""Synthesize generated folders and tabulate the mkCore row.

    python3.11 synth/run_synth.py 3_8 9_8 9_8_fixed [-j N]     (default: all)
    python3.11 synth/run_synth.py --fixed [3_8 ...] [-j N] [--timeout MIN]
    python3.11 synth/run_synth.py [--fixed] --parse-only

Vivado must be in PATH. Reports are copied into each generated folder. The table
goes to reports/synth_results.csv, or with --fixed, which reads generated_fixed/,
to reports/synth_results_fixed.csv. All values are for the mkCore instance, so the
mkHardware source and reduction logic are excluded.

The fixed table always has one row per sweep point. A point without a finished run
has empty values and the reason in the status column.
"""
import argparse
import csv
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GEN = ROOT / "generated"
CSV = ROOT / "reports" / "synth_results.csv"
WORK = ROOT / "build" / "synth"
FIXED, TIMEOUT = False, None
SWEEP = [f"{k}_{p}" for p in (2, 4, 8, 16, 32, 64, 128, 256, 512) for k in (3, 5, 7, 9)]
FIXED_FIELDS = ["BRAM36_equiv", "WNS_ns", "expected_merged_bits", "synth_seconds", "status"]
LOCK = threading.Lock()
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
    if FIXED:
        if man["mode"] != "fixed":
            raise RuntimeError(f"{tag}: manifest says mode={man['mode']}")
        k, p = int(man["K_MAX"]), int(man["P_MAX"])
        r["BRAM36_equiv"] = r["RAMB36"] + 0.5 * r["RAMB18"]
        r["WNS_ns"] = re.search(r"WNS\(ns\).*\n[\s-]*\n\s*(-?[\d.]+)",
                                (d / "timing_synth.rpt").read_text()).group(1)
        r["expected_merged_bits"] = k * (p + k - 1) * int(man["D"])
    return r


def write_fixed_csv():
    """All sweep points, with a reason for every one that has no values."""
    rows = []
    for tag in SWEEP:
        state = WORK / tag / "state.json"
        s = json.loads(state.read_text()) if state.exists() else {}
        status = s.get("status", "not run")
        if not (GEN / tag / "manifest.txt").exists():
            status = "not built"
        r = {"K": tag.split("_")[0], "P": tag.split("_")[1], "mode": "fixed"}
        if status == "PASS":
            r.update(row(tag), synth_seconds=s["seconds"])
        rows.append(dict(r, status=status))
    rows.sort(key=lambda r: (int(r["K"]), int(r["P"])))
    with CSV.open("w", newline="") as f:
        w = csv.DictWriter(f, FIELDS + FIXED_FIELDS, lineterminator="\n")
        w.writeheader()
        w.writerows(rows)
    return rows


def finish(tag, status, seconds, message):
    if FIXED:
        with LOCK:
            (WORK / tag / "state.json").write_text(json.dumps(dict(status=status, seconds=seconds)))
            write_fixed_csv()
    return tag, message


def synth(tag):
    work = WORK / tag
    if not (GEN / tag / "manifest.txt").exists():
        return tag, f"FAIL {tag}: not built"
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)
    for f in ("utilization.rpt", "utilization_hier.rpt", "timing_synth.rpt"):
        (GEN / tag / f).unlink(missing_ok=True)
    finish(tag, "running", None, "")
    t = time.time()
    with (work / "stdout.log").open("w") as log:
        proc = subprocess.Popen(["vivado", "-mode", "batch", "-source",
                                 str(ROOT / "synth" / "run_synth.tcl"), "-tclargs",
                                 str(GEN / tag), PART], cwd=work, stdout=log,
                                stderr=subprocess.STDOUT, start_new_session=True)
        try:
            rc = proc.wait(TIMEOUT)
        except subprocess.TimeoutExpired:
            os.killpg(proc.pid, signal.SIGKILL)
            proc.wait()
            why = f"stopped after {TIMEOUT / 60:.0f} min without finishing"
            return finish(tag, "FAIL: " + why, None, f"FAIL {tag}: {why}")
    secs = round(time.time() - t)
    text = (work / "stdout.log").read_text()
    if rc or "SYNTH_DONE" not in text:
        err = [x for x in text.splitlines() if x.startswith("ERROR")]
        why = err[0] if err else f"exit code {rc}"
        return finish(tag, "FAIL: " + why, None, f"FAIL {tag}: {why}")
    for f in ("utilization.rpt", "utilization_hier.rpt", "timing_synth.rpt"):
        shutil.copyfile(work / f, GEN / tag / f)
    try:
        r = row(tag)
    except RuntimeError as e:
        return finish(tag, f"FAIL: {e}", None, f"FAIL {e}")
    return finish(tag, "PASS", secs, f"PASS {tag} {secs}s LUT={r['LUT']} LUTRAM={r['LUTRAM']} SRL={r['SRL']} "
                 f"FF={r['FF']} RAMB36={r['RAMB36']} RAMB18={r['RAMB18']} "
                 f"mkMerge_FF={r['mkMerge_FF']} window_bits={r['window_bits']}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("tags", nargs="*")
    ap.add_argument("-j", type=int, default=1)
    ap.add_argument("--parse-only", action="store_true")
    ap.add_argument("--fixed", action="store_true")
    ap.add_argument("--timeout", type=float, help="minutes per run")
    a = ap.parse_args()
    global GEN, CSV, WORK, FIXED, TIMEOUT
    TIMEOUT = a.timeout * 60 if a.timeout else None
    if a.fixed:
        FIXED = True
        GEN = ROOT / "generated_fixed"
        CSV = ROOT / "reports" / "synth_results_fixed.csv"
        WORK = ROOT / "build" / "synth_fixed"
    every = SWEEP if a.fixed else sorted(
        (d.name for d in GEN.iterdir() if (d / "manifest.txt").exists()), key=order)
    failed = 0
    if not a.parse_only:
        env = shutil.which("vivado")
        if not env:
            sys.exit("vivado is not in PATH")
        with ThreadPoolExecutor(a.j) as ex:
            for _, msg in ex.map(synth, a.tags or every):
                print(msg, flush=True)
                failed += msg.startswith("FAIL")
    if a.fixed:
        rows = write_fixed_csv()
        done = sum(r["status"] == "PASS" for r in rows)
        print(f"{done} of {len(rows)} points finished, {CSV.relative_to(ROOT)}")
        return 1 if failed else 0
    rows = [row(t) for t in every if (GEN / t / "utilization_hier.rpt").exists()]
    with CSV.open("w", newline="") as f:
        w = csv.DictWriter(f, FIELDS, lineterminator="\n")
        w.writeheader()
        w.writerows(rows)
    print(f"{len(rows)} rows in {CSV.relative_to(ROOT)}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
