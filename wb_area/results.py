#!/usr/bin/env python3
"""Collect the reports of all 16 entries into results.csv and REPORT.md.

    python3 wb_area/results.py

Values are read from the Vivado reports and nowhere else. An entry without a
finished synthesis keeps empty values and says why.
"""
import csv
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
WIDTH = 2048
ENTRIES = [(k, p) for p in (4, 16, 64, 256) for k in (3, 5, 7, 9)]
FIELDS = ("K P W validation LUT LUTRAM SRL FF RAMB36 RAMB18 BRAM36_equiv DSP mkLine_LUT "
          "mkLine_FF mkMerge_LUT mkMerge_FF WNS_ns status").split()
COLUMNS = ["Total LUTs", "LUTRAMs", "SRLs", "FFs", "RAMB36", "RAMB18", "URAM", "DSP Blocks"]


def hierarchy(path):
    """{module: {column: value}}, using the total row of each module."""
    rows, header = {}, None
    for line in open(path):
        if not line.startswith("|"):
            continue
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if cells[0] == "Instance":
            header = cells
        elif header is None:
            continue
        elif not cells[0].startswith("("):      # "(name)" rows leave out the children
            rows.setdefault(cells[1], {c: int(cells[header.index(c)]) for c in COLUMNS})
        else:
            rows["glue of " + cells[1]] = {c: int(cells[header.index(c)]) for c in COLUMNS}
    return rows


def wns(path):
    lines = open(path).read().splitlines()
    i = next(n for n, x in enumerate(lines) if x.split()[:1] == ["WNS(ns)"])
    return float(lines[i + 2].split()[0])


def row(k, p):
    d = HERE / "entries" / f"{k}_{p}"
    r = dict.fromkeys(FIELDS, "")
    r.update(K=k, P=p, W=WIDTH, status="not run")
    if not (d / "status.txt").exists():
        return r
    r["status"] = (d / "status.txt").read_text().strip()
    checks = (d / "validation.txt").read_text() if (d / "validation.txt").exists() else ""
    if "PASS wrapper" in checks:
        r["validation"] = "soc" if "PASS SoC" in checks else "standalone"
    if r["status"] != "PASS":
        return r
    h = hierarchy(d / "reports" / "utilization_hier.rpt")
    core, line, merge = h["wb_core"], h["mkLine"], h["mkMerge"]
    glue = h.get("glue of wb_core", dict.fromkeys(COLUMNS, 0))
    for c in COLUMNS:
        if core[c] != line[c] + merge[c] + glue[c]:
            sys.exit(f"{k}_{p}: {c} of wb_core is not mkLine + mkMerge + glue")
    if core["URAM"]:
        r["status"] = "FAIL: the overlap memory went to UltraRAM"
        return r
    r.update(LUT=core["Total LUTs"], LUTRAM=core["LUTRAMs"], SRL=core["SRLs"], FF=core["FFs"],
             RAMB36=core["RAMB36"], RAMB18=core["RAMB18"],
             BRAM36_equiv=core["RAMB36"] + core["RAMB18"] / 2, DSP=core["DSP Blocks"],
             mkLine_LUT=line["Total LUTs"], mkLine_FF=line["FFs"],
             mkMerge_LUT=merge["Total LUTs"], mkMerge_FF=merge["FFs"],
             WNS_ns=wns(d / "reports" / "timing_summary.rpt"))
    return r


def markdown(rows):
    names = ["K", "P", "LUT", "FF", "BRAM36_equiv", "mkLine_LUT", "mkLine_FF", "mkMerge_LUT",
             "mkMerge_FF", "WNS_ns", "validation", "status"]
    out = ["K", "P", "LUT", "FF", "BRAM36", "mkLine LUT", "mkLine FF", "mkMerge LUT",
           "mkMerge FF", "WNS (ns)", "Validated in", "Status"]
    lines = ["| " + " | ".join(out) + " |", "|" + "---:|" * 10 + "---|---|"]
    where = {"soc": "Piccolo", "standalone": "standalone test", "": ""}
    for r in rows:
        r = dict(r, validation=where[r["validation"]])
        lines.append("| " + " | ".join(str(r[n]) for n in names) + " |")
    return "\n".join(lines) + "\n"


def main():
    rows = [row(k, p) for k, p in ENTRIES]
    with open(HERE / "results.csv", "w", newline="") as f:
        w = csv.DictWriter(f, FIELDS, lineterminator="\n")
        w.writeheader()
        w.writerows(rows)
    report = HERE / "REPORT.md"
    text = report.read_text()
    head, rest = text.split("<!-- results -->\n", 1)
    tail = rest.split("<!-- end of results -->", 1)[1]
    report.write_text(head + "<!-- results -->\n" + markdown(rows) + "<!-- end of results -->" + tail)
    done = sum(r["status"] == "PASS" for r in rows)
    print(f"wb_area/results.csv: {done} of {len(rows)} entries synthesized")


if __name__ == "__main__":
    main()
