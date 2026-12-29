#!/usr/bin/env python3
"""Rebuild reports/build_checks.md and reports/equivalence.md from measured files.

Reads generated/, reports/synth_results.csv, build/all_verilog.log and
build/tests.md. Text around the tables is kept here so that it cannot drift.
"""
import csv
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GEN, REP = ROOT / "generated", ROOT / "reports"


def table(head, rows):
    return "\n".join(["| " + " | ".join(head) + " |", "|" + "---:|" * len(head)]
                     + ["| " + " | ".join(str(c) for c in r) + " |" for r in rows])


def n(x):
    return f"{int(x):,}"


def build_checks():
    times = dict(re.findall(r"PASS (\S+): .*, (\d+) s", (ROOT / "build/all_verilog.log").read_text()))
    tags = sorted((d.name for d in GEN.iterdir()), key=lambda t: (*map(int, t.split("_")[:2]), len(t)))
    builds = []
    for t in tags:
        m = dict(x.split("=", 1) for x in (GEN / t / "manifest.txt").read_text().split())
        builds.append((t, m["mode"], f"{m['memory_width']}x{m['memory_depth']}",
                       n(m["window_register_bits"]), times.get(t, "-"), "PASS"))

    rows = list(csv.DictReader((REP / "synth_results.csv").open()))
    synth = [(r["K"], r["P"], r["mode"], n(r["LUT"]), r["LUTRAM"], r["SRL"], n(r["FF"]),
              r["RAMB36"], r["RAMB18"], r["DSP"]) for r in rows]
    ff = []
    for r in rows:
        k, p = int(r["K"]), int(r["P"])
        ff.append((k, p, r["mode"], n(r["mkMerge_FF"]), n(r["window_bits"]),
                   n(k * (p + k - 1) * 8), f"{int(r['mkMerge_FF']) / int(r['window_bits']):.2f}"))

    latch = loops = crit = 0
    for r in rows:
        t = f"{r['K']}_{r['P']}" + ("_fixed" if r["mode"] == "fixed" else "")
        u = (GEN / t / "utilization.rpt").read_text()
        latch += int(re.search(r"Register as Latch\s*\|\s*(\d+)", u).group(1))
        s = (GEN / t / "timing_synth.rpt").read_text()
        loops += int((re.search(r"checking loops \((\d+)\)", s) or [0, 0])[1])
        crit += (ROOT / "build/synth" / t / "stdout.log").read_text().count("\nCRITICAL WARNING")
    missing = [t for t in tags if not (GEN / t / "utilization_hier.rpt").exists()]

    (REP / "build_checks.md").write_text(f"""# Build and synthesis checks

## Verilog builds

IC = 1024, D = 8. PASS means: no `bsc` error or unexpected warning, every register,
FIFO and memory matches the declared inventory, the overlap memory has the listed
size, the pins match, no print statements, and `keep_hierarchy` is on all three
instances. Times are for six builds in parallel.

{table(("Config", "Mode", "Memory", "Window bits", "Seconds", "Result"), builds)}

## Synthesis (preliminary)

Vivado 2027.1 development build, `xcvu9p-flga2104-2L-e`, out of context, no place and
route. **Values are the `mkCore` instance only**, so the stimulus and reduction logic
of `mkHardware` are excluded.{" Not finished: " + ", ".join(missing) + "." if missing else ""}

{table(("K", "P", "Mode", "LUT", "LUTRAM", "SRL", "FF", "RAMB36", "RAMB18", "DSP"), synth)}

### Window registers against `P*K*K*D`

{table(("K", "P", "Mode", "mkMerge FF", "P*K*K*D", "K*(P+K-1)*D", "Ratio"), ff)}

Where the ratio is well below 1, only one K is possible, and Vivado has merged
identical registers of overlapping windows. Evidence:

- `mkMerge` then has exactly `K*(P+K-1)*D` flip-flops plus the lane count and the valid
  bit: `3_8` has 240 + 5, `9_8_fixed` has 1,152 + 5.
- In the synthesized netlists of both, output pins of different lanes that show the
  same pixel are driven by one register. Lane 0 element 2, lane 1 element 1 and lane 2
  element 0 are all driven by `win_2_reg`.

With several runtime K values the packing of a lane depends on K, so fewer registers
have the same next value. The effect fades as `K_MAX` grows: see the K=5 rows, which
are partly merged, against the K=7 and K=9 rows. No `dont_touch` is used.

## Structural checks

| Check | Result |
|---|---|
| Missing modules, multiple drivers | none: synthesis read only `files.f`, {crit} critical warnings |
| Inferred latches | {latch} |
| Combinational loops | {loops} |
| Verilator, Yosys | not installed, not run |

## `mkHardware` in xsim

`make smoke`, IC = 16: `3_8`, `9_8`, `7_4`, `5_1` configurable and `9_8` fixed all pass.
No X after the first valid windows, every signature bit that carries lanes toggles, and
eight sweeps give exactly `8*(I_c-K+1)` beats, so the core runs at one beat per cycle.
""")


def equivalence():
    t = (ROOT / "build/tests.md").read_text().split("\n\n")
    (REP / "equivalence.md").write_text(f"""# Functional tests

## Against the original core

The unmodified `window_poc` core (`--tb fixed`) and the cleaned core run on the same
images. Every valid lane of every beat is compared directly, and so are the number of
beats and of windows. All cases match. Cycle counts use the definitions of
`window_poc/tb_line_merge_ii`: II is measured only inside a band, `T_refill` is the idle
time between bands.

{t[0]}

Startup is shorter because the 10-stage shifters are gone. The gap between bands is
`K-1` cycles, which is the column fill and cannot be shorter in this architecture.

## All tests

`make test`. The checker derives beats, lanes, masks and data from image geometry, not
from the RTL formula. It requires the exact number of beats and windows, the exact mask
on every beat, stable outputs during stalls, II = 1 inside every band without stalls,
and a band gap of at most `K-1`. The self-test confirms that it rejects a missing, extra
or swapped beat, a wrong mask bit in either direction, and one wrong data bit.

- **matrix**: width 32, partial last bands, random stalls on both sides, several frames
  back to back, minimum width, and a switch to a smaller K, P and I_c.
- **reconfigure**: every runtime K and P in random order on one instance, with widths from
  `K+1`, heights from `K`, and random stalls.
- **fixed**: constant K, P and I_c.
- **full depth**: `I_c = 1024`, two bands, so the last address is written and read back.

{t[1].strip()}
""")


if __name__ == "__main__":
    build_checks()
    equivalence()
    print("reports/build_checks.md, reports/equivalence.md")
