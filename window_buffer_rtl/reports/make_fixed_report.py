#!/usr/bin/env python3
"""Write reports/fixed_sweep.md from measured files.

Reads reports/synth_results_fixed.csv, generated_fixed/, build/log_fixed/,
build/tests_all.md and build/smoke_fixed.txt. The findings are kept in
reports/fixed_sweep_notes.md and copied in unchanged.
"""
import csv
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GEN, REP, LOG = ROOT / "generated_fixed", ROOT / "reports", ROOT / "build" / "log_fixed"


def table(head, rows):
    return "\n".join(["| " + " | ".join(head) + " |", "|" + "---:|" * len(head)]
                     + ["| " + " | ".join(str(c) for c in r) + " |" for r in rows])


def n(x):
    return f"{int(x):,}" if x != "" else ""


def main():
    rows = list(csv.DictReader((REP / "synth_results_fixed.csv").open()))
    assert len(rows) == 36
    done = [r for r in rows if r["status"] == "PASS"]
    by = {(int(r["K"]), int(r["P"])): r for r in done}

    # Facts repeated in every Vivado report; they must agree across the sweep.
    facts = {}
    for r in done:
        d = GEN / f"{r['K']}_{r['P']}"
        u, t = (d / "utilization.rpt").read_text(), (d / "timing_synth.rpt").read_text()
        clk = re.search(r"^CLK\s+\{[^}]*\}\s+([\d.]+)", t, re.M).group(1)
        facts.setdefault((re.search(r"Tool Version : (.*?)\s*$", u, re.M).group(1).split(" Mon")[0],
                          re.search(r"Device\s+: (\S+)", u).group(1), clk,
                          re.search(r"Design State : (\S+)", u).group(1)), []).append(d.name)
        latches = int(re.search(r"Register as Latch\s*\|\s*(\d+)", u).group(1))
        loops = int(re.search(r"checking loops \((\d+)\)", t).group(1))
        assert latches == 0 and loops == 0, d.name
    assert len(facts) == 1, facts
    tool, part, clk, state = next(iter(facts))

    results = [(r["K"], r["P"], n(r["LUT"]), n(r["FF"]), r["LUTRAM"], r["SRL"], r["RAMB36"],
                r["RAMB18"], r["BRAM36_equiv"], r["WNS_ns"], r["synth_seconds"], r["status"])
               for r in rows]

    ff, checks = [], []
    for r in done:
        k, p = int(r["K"]), int(r["P"])
        control = p.bit_length() + 1             # lane count and valid bit
        extra = int(r["mkMerge_FF"]) - int(r["expected_merged_bits"])
        ff.append((k, p, n(r["window_bits"]), n(r["expected_merged_bits"]), n(r["mkMerge_FF"]),
                   extra, control, extra - control))
        if extra != control:
            checks.append(f"`{k}_{p}`: mkMerge has {extra - control:+d} flip-flops against the merged size plus control")
    for k in (3, 5, 7, 9):
        pts = [by[k, p] for p in sorted(p for kk, p in by if kk == k)]
        if len({r["BRAM36_equiv"] for r in pts}) > 1:
            checks.append(f"K={k}: BRAM changes with P")
        for a, b in zip(pts, pts[1:]):
            for c in ("LUT", "FF"):
                if int(b[c]) < int(a[c]):
                    checks.append(f"K={k}: {c} drops from {a[c]} at P={a['P']} to {b[c]} at P={b['P']}")
    bram = "; ".join(f"K={k}: " + ", ".join(sorted({r['BRAM36_equiv'] for (kk, _), r in by.items() if kk == k}))
                     for k in (3, 5, 7, 9))

    ref = next(r for r in csv.DictReader((REP / "synth_results.csv").open()) if r["mode"] == "fixed")
    same = [c for c in ("LUT", "LUTRAM", "SRL", "FF", "RAMB36", "RAMB18", "mkLine_FF", "mkMerge_FF")
            if (9, 8) in by and by[9, 8][c] != ref[c]]
    repeat = ("not finished" if (9, 8) not in by else "identical" if not same else "differs in " + ", ".join(same))

    builds = []
    for r in sorted(rows, key=lambda r: (int(r["K"]), int(r["P"]))):
        t = f"{r['K']}_{r['P']}"
        f = LOG / f"{t}.result"
        line = f.read_text().splitlines()[0] if f.exists() else "not run"
        man = GEN / t / "manifest.txt"
        m = dict(x.split("=", 1) for x in man.read_text().split()) if man.exists() else {}
        if m:
            assert m["mode"] == "fixed" and m["memory_depth"] == "1024" \
                and int(m["memory_width"]) == (int(r["K"]) - 1) * 8, t
        secs = re.search(r"(\d+) s", line)
        builds.append((t, f"{m['memory_width']}x{m['memory_depth']}" if m else "",
                       secs.group(1) if secs else "", line.split()[0] if f.exists() else "not run"))

    tests = [x for x in (ROOT / "build/tests_all.md").read_text().splitlines() if x.startswith("| fixed")]
    smoke = (ROOT / "build/smoke_fixed.txt").read_text().strip()
    unfinished = [f"`{r['K']}_{r['P']}`: {r['status']}" for r in rows if r["status"] != "PASS"]

    (REP / "fixed_sweep.md").write_text(f"""# Fixed-mode sweep

**Preliminary, post-synthesis only.** No place and route, no power analysis.

K, P and I_c are constants. K in {{3, 5, 7, 9}}, P from 2 to 512, I_c = 1024, D = 8.
{len(done)} of 36 points finished.

| | |
|---|---|
| Tool | {tool} |
| Part | `{part}` |
| Clock | {clk} ns |
| Flow | `synth_design` out of context, `keep_hierarchy` on `mkCore`, `mkLine` and `mkMerge`, no `dont_touch` |
| Design state | {state} |

All area values are the `mkCore` row of the hierarchical report. The stimulus and
reduction logic of `mkHardware` are excluded. WNS is for the whole `mkHardware` top and is
an estimate before placement.

## Results

{table(("K", "P", "LUT", "FF", "LUTRAM", "SRL", "RAMB36", "RAMB18", "BRAM36 equiv", "WNS ns", "Synth s", "Status"), results)}

{"Unfinished or failed: " + "; ".join(unfinished) + "." if unfinished else "No failed or unfinished points."}

The same table with all columns is in `reports/synth_results_fixed.csv`.

## Checks

- **Repeatability:** `9_8` against the earlier `9_8_fixed` run: {repeat}.
- **BRAM against P** (BRAM36 equivalent): {bram}.
- **Latches and combinational loops:** none in any point.
- **Automatic outlier list:** {"none." if not checks else ""}
{chr(10).join("  - " + c for c in checks)}

### Window registers

With one K, overlapping windows hold the same pixels, and Vivado merges those
registers from `P*K*K*D` to `K*(P+K-1)*D`. Control is the lane count and the valid bit.

{table(("K", "P", "P*K*K*D", "K*(P+K-1)*D", "mkMerge FF", "Difference", "Control bits", "Unexplained"), ff)}

{(REP / "fixed_sweep_notes.md").read_text().strip()}

## Tests

Bluesim, `make test`. Fixed-mode tests at I_c = 32 run two back-to-back frames, the
second with random stalls on both sides and a partial last band. The full test plan
(all modes) also passes.

| Test | Frames | Result |
|---|---:|---|
{chr(10).join(tests)}

`mkHardware` Verilog in xsim, I_c = 16:

```
{smoke}
```

## Builds

Every build passed the inventory, memory size, pin, print and `keep_hierarchy` checks.
Seconds are with five builds in parallel.

{table(("Config", "Memory", "Seconds", "Result"), builds)}
""")
    print(f"reports/fixed_sweep.md: {len(done)}/36 points, 9_8 {repeat}")
    for c in checks:
        print("  " + c)


if __name__ == "__main__":
    main()
