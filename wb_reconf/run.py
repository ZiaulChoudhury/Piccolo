#!/usr/bin/env python3
"""Build, validate and synthesize Piccolo with and without the window buffer.

    python3 wb_reconf/run.py validate [stock fixed reconf]
    python3 wb_reconf/run.py synth    [stock fixed reconf]
    python3 wb_reconf/run.py results

validate builds the whole SoC with the Piccolo Makefile, runs the tests on it, and
keeps the Verilog of mkCore that ran in builds/<build>/rtl. synth takes only that
Verilog, and only if the tests passed. The files under builds/ of the repository are
restored afterwards.
"""
import csv
import hashlib
import os
import re
import shutil
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent
SOC = REPO / "builds" / "RV32ACIMU_Piccolo_verilator"
LIB = REPO / "src_bsc_lib_RTL"
WORK = HERE / "build"
PART = "xcvu9p-flga2104-2L-e"
XDC = "create_clock -period 10.000 -name CLK [get_ports CLK]\n"
KEEP = '(* keep_hierarchy = "yes" *) '
# Stock Piccolo is src_Core of the first commit of this repository, which is upstream
# Piccolo unchanged. The current CPU_Stage2.bsv does not work with ISA_WIN off: its enq
# sends a data-cache request for every instruction. See REPORT.md.
STOCK_COMMIT = "7b5a885"
BUILDS = {
    "stock": ["ISA_WIN=0"],
    "fixed": ["WINDOW_LB=../wb_area/entries/9_16/src", "LPACE=0"],
    "reconf": ["WINDOW_LB=../wb_reconf/src", "LPACE=0"],
}
# BSC_COMPILATION_FLAGS of the SoC build that affect these two modules, plus the
# schedule report. The result is compared with the Verilog of the SoC build.
BSC = """-keep-fires -aggressive-conditions -no-warn-action-shadowing -no-show-timestamps
  -check-assert -suppress-warnings G0020 +RTS -K2000M -RTS -show-range-conflict
  -show-schedule -steps-max-intervals 1600000 -cpp -Xcpp -I. -Xcpp -DLPACE=0""".split()

sys.path.insert(0, str(HERE / "tb"))
import check        # noqa: E402


class Failed(Exception):
    pass


def sh(cmd, cwd, log=None, timeout=None, ok=(0,)):
    env = {k: v for k, v in os.environ.items() if k != "ARGV0"}
    r = subprocess.run([str(c) for c in cmd], cwd=cwd, text=True, env=env, timeout=timeout,
                       errors="replace", stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if log:
        log.write_text(r.stdout)
    if r.returncode not in ok:
        raise Failed(f"{Path(str(cmd[0])).name} exited with {r.returncode}\n"
                     + "\n".join(r.stdout.splitlines()[-20:]))
    return r.stdout


def sha(data):
    return hashlib.sha256(data if isinstance(data, bytes) else data.read_bytes()).hexdigest()


def fresh(d):
    shutil.rmtree(d, ignore_errors=True)
    d.mkdir(parents=True, exist_ok=True)
    return d


class Log:
    """Prints and collects the lines of a validation log."""
    def __init__(self, path):
        self.path, self.lines = path, []

    def __call__(self, text):
        print(text, flush=True)
        self.lines.append(text)
        self.path.write_text("\n".join(self.lines) + "\n")


# ---- SoC build and tests

def restore():
    sh(["git", "checkout", "-q", "--", SOC / "Verilog_RTL"], REPO)
    sh(["git", "clean", "-fdxq", "--", "builds"], REPO)


def instances(text):
    return set(re.findall(r"^  (\w+) (?:#\([^;]*?\)\s*)?\w+\(\.", text, re.M))


def collect(top, dest):
    """Copy the module top and everything it instantiates."""
    todo, done = [top], set()
    while todo:
        m = todo.pop()
        if m in done:
            continue
        done.add(m)
        src = next((d / f"{m}.v" for d in (SOC / "Verilog_RTL", LIB) if (d / f"{m}.v").exists()), None)
        if src is None:
            raise Failed(f"no Verilog for {m}")
        shutil.copyfile(src, dest / src.name)
        todo += instances(src.read_text())


def elf(name, *defs):
    out = WORK / f"{name}.elf"
    sh(["./piccolo-clang", "-O2", "-Wall", *defs, "examples/window_poc_reconf.c", "-o", out],
       REPO / "sdk")
    return out


def simulate(sim, program, work, timeout=3000):
    fresh(work)
    to_hex = os.environ.get("PICCOLO_ELF_TO_HEX", REPO / "Tests" / "elf_to_hex" / "elf_to_hex")
    sh([to_hex, program, "Mem.hex"], work)
    try:
        return sh([sim, "+v0", "+tohost"], work, work / "out.txt", timeout, ok=range(256))
    except subprocess.TimeoutExpired:
        return "TIMEOUT"


def program_test(log, sim, name, program, want):
    out = simulate(sim, program, WORK / "sim" / name)
    lines = [x for x in out.splitlines()
             if re.match(r"(FRAME|MISMATCH|RECONF|\d+ of \d+ frames)", x)]
    passed = want in lines and not (want == "RECONF PASS" and "RECONF FAIL" in lines)
    log(f"\n--- {name}: must print {want}")
    log("\n".join(lines) or out[-500:])
    if not passed:
        raise Failed(f"{name}: no {want}")


def isa_tests(log, sim):
    tests = sorted(p for p in (REPO / "Tests" / "isa").iterdir()
                   if re.fullmatch(r"rv32(ui|um|ua|uc|mi)-p-\w+", p.name))

    def one(p):
        out = simulate(sim, p, WORK / "sim" / p.name, 300)
        return p.name, bool(re.search(r"^PASS", out, re.M)) and not re.search(r"^FAIL", out, re.M)
    with ThreadPoolExecutor(6) as ex:
        res = list(ex.map(one, tests))
    log(f"\n--- standard ISA tests: {sum(ok for _, ok in res)} of {len(res)} pass")
    log(" ".join(n + ("" if ok else "=FAIL") for n, ok in res))
    return {n for n, ok in res if not ok}


def bench(src, work, stall, rtl=None):
    """Run tb/TbReconf.bsv on the buffer in src. With rtl, the Verilog there must be
    the same, and is what gets simulated. Returns (errors, summary lines)."""
    fresh(work)
    for f in [*src.iterdir(), HERE / "tb" / "TbReconf.bsv"]:
        shutil.copyfile(f, work / f.name)
    (work / "tb_config.bsvh").write_text(check.config(stall))
    out = sh(["bsc", "-u", "-elab", "-verilog", *BSC, "TbReconf.bsv"], work, work / "bsc.txt")
    if "can never fire" in out:
        raise Failed("standalone: a rule can never fire")
    for m in ("mkLine", "mkMerge"):
        if rtl and (work / f"{m}.v").read_bytes() != (rtl / f"{m}.v").read_bytes():
            raise Failed(f"{m}.v: SoC build and standalone compile differ")
        if re.search(r"^Blocking rules: (?!\(none\))", (work / f"{m}.sched").read_text(), re.M):
            raise Failed(f"{m}: a rule or method blocks another")
    flags = ["--cc", "--exe", "--build", "--no-timing", "-j", "4", "-O3", "--x-initial",
             "unique", "--x-assign", "unique", "-Wno-fatal", "-Wno-lint", "-Wno-style",
             "-DBSV_NO_INITIAL_BLOCKS", "--top-module", "mkTbReconf", "--Mdir", "obj", "-o", "sim"]
    if os.environ.get("LDFLAGS"):
        flags += ["-LDFLAGS", os.environ["LDFLAGS"]]
    dut = rtl or work
    sh(["verilator", *flags, "mkTbReconf.v", LIB / "BRAM2.v", dut / "mkLine.v", dut / "mkMerge.v",
        HERE / "tb" / "sim_main.cpp"], work, work / "verilator.txt")
    out = sh(["obj/sim", "+verilator+rand+reset+2", "+verilator+seed+7"], work)
    errors, lines = check.check(work / "tb.log", stall)
    if "TIMEOUT" in out:
        errors.insert(0, out.splitlines()[0])
    (work / "tb.log").unlink()
    return errors, lines


def standalone(log, rtl):
    """The buffer alone. Simulates the Verilog of the SoC build."""
    for stall in (False, True):
        errors, lines = bench(HERE / "src", WORK / ("stall" if stall else "free"), stall, rtl)
        log(f"\n--- standalone, {'random pauses on input and output' if stall else 'free-running'}")
        log("\n".join(lines + errors[:10]))
        if errors:
            raise Failed("standalone test: " + errors[0])
    log("standalone: mkLine.v and mkMerge.v are byte for byte those of the SoC build")


def stock_sources(log):
    """The files of src_Core that changed since STOCK_COMMIT, as they were then."""
    d = fresh(WORK / "stock_src")
    names = sh(["git", "diff", "--name-only", STOCK_COMMIT, "--", "src_Core"], REPO).split()
    for n in names:
        if n.endswith("/WindowBuffer.bsv"):
            continue
        text = subprocess.run(["git", "show", f"{STOCK_COMMIT}:{n}"], cwd=REPO, check=True,
                              stdout=subprocess.PIPE).stdout
        (d / Path(n).name).write_bytes(text)
        log(f"  {sha(text)}  {n} of {STOCK_COMMIT}")
    return [f"CUSTOM_DIRS={d}"]


def validate(build):
    dest = HERE / "builds" / build
    rtl = fresh(dest / "rtl")
    (dest / "manifest.txt").unlink(missing_ok=True)
    WORK.mkdir(exist_ok=True)
    log = Log(dest / "validation.txt")
    log(f"{build}: make {' '.join(BUILDS[build])}")
    extra = stock_sources(log) if build == "stock" else []
    if sh(["git", "status", "--porcelain", "--", SOC / "Verilog_RTL"], REPO):
        raise Failed("builds/ has local changes; restore them first")
    try:
        sh(["make", "full_clean"], SOC)
        out = sh(["make", *BUILDS[build], *extra, "compile"], SOC, WORK / f"{build}_compile.txt")
        if "can never fire" in out:
            raise Failed("bsc: a rule can never fire")
        log("bsc reports no rule that can never fire")
        shutil.rmtree(SOC / "obj_dir", ignore_errors=True)
        sh(["make", *BUILDS[build], *extra, "simulator"], SOC, WORK / f"{build}_simulator.txt")
        sim = WORK / f"sim_{build}"
        shutil.copy2(SOC / "exe_HW_sim", sim)
        collect("mkCore", rtl)
        has_window = (rtl / "mkWindowBuffer.v").exists()
        if has_window != (build != "stock"):
            raise Failed(f"window buffer present: {has_window}")
    finally:
        restore()
    if build == "reconf":
        standalone(log, rtl)
        program_test(log, sim, "runtime switching", elf("reconf"), "RECONF PASS")
        program_test(log, sim, "one wrong pixel", elf("reconf_bad", "-DINJECT_BAD_PIXEL"), "RECONF FAIL")
    if build != "stock":
        one = ["-DONE_K=9", "-DONE_W=2048", "-DONE_S=2"] + (["-DFIXED"] if build == "fixed" else [])
        program_test(log, sim, "K=9 W=2048", elf(f"one_{build}", *one), "RECONF PASS")
    failed = isa_tests(log, sim)
    if failed:
        raise Failed(f"ISA tests failed: {sorted(failed)}")
    (dest / "manifest.txt").write_text(
        f"Verilog of mkCore, make {' '.join(BUILDS[build])}, as simulated. SHA-256:\n"
        + "".join(f"{sha(f)}  rtl/{f.name}\n" for f in sorted(rtl.glob('*.v'))))
    log("\nVALIDATION PASS")


# ---- synthesis

def prepare(build):
    """Copy the validated Verilog and add keep_hierarchy to three instances."""
    dest = HERE / "builds" / build
    if "VALIDATION PASS" not in (dest / "validation.txt").read_text().splitlines():
        raise Failed("not validated")
    work = fresh(WORK / f"synth_{build}")
    listed = re.findall(r"^(\w{64})  rtl/(\S+)$", (dest / "manifest.txt").read_text(), re.M)
    edits = []
    for digest, name in listed:
        data = (dest / "rtl" / name).read_bytes()
        if sha(data) != digest:
            raise Failed(f"{name} is not the validated file")
        text, n = re.subn(r"^  ((?:mkWindowBuffer|mkLine|mkMerge) \w+\()", rf"  {KEEP}\1",
                          data.decode(), flags=re.M)
        if text.replace(KEEP, "").encode() != data:
            raise Failed(f"{name}: more than the attribute changed")
        (work / name).write_text(text)
        edits += [f"{name}: keep_hierarchy on {n} instance(s)"] if n else []
    if len(edits) != (0 if build == "stock" else 2):
        raise Failed(f"keep_hierarchy: {edits}")
    (work / "constraints.xdc").write_text(XDC)
    return work, edits


def synth(build):
    dest = HERE / "builds" / build
    status = dest / "status.txt"
    status.unlink(missing_ok=True)
    work, edits = prepare(build)
    t = time.time()
    reports = fresh(dest / "reports")
    out = sh(["vivado", "-mode", "batch", "-nojournal", "-nolog", "-source", HERE / "synth.tcl",
              "-tclargs", work, reports, PART], work, WORK / f"vivado_{build}.txt", 6 * 3600)
    if "SYNTH_DONE" not in out:
        raise Failed("synthesis did not finish")
    # Each distinct warning once, without paths and bus indices.
    warnings = {re.sub(r"(Port \S+?)\[\d+\]", r"\1", x).replace(f"{REPO}/", "").replace(f"{work}/", "")
                for x in out.splitlines() if re.match(r"(CRITICAL )?WARNING|ERROR", x)}
    (reports / "vivado_warnings.txt").write_text("\n".join(sorted(warnings)) + "\n")
    version = re.search(r"Vivado v\S+", out)
    (dest / "synthesis.txt").write_text(
        f"{version[0] if version else 'Vivado'}, {PART}, top mkCore, out of context, -max_uram 0\n"
        f"{XDC}Added after bsc, nothing else changed:\n"
        + "".join(f"  {e}\n" for e in edits or ["nothing"]))
    status.write_text("PASS\n")
    print(f"PASS synthesis of {build} in {time.time() - t:.0f} s", flush=True)


# ---- results

COLUMNS = {"LUT": "Total LUTs", "LUTRAM": "LUTRAMs", "FF": "FFs", "BRAM36": "RAMB36",
           "BRAM18": "RAMB18", "DSP": "DSP Blocks"}
PARTS = ["Line buffer", "Merge unit", "Wrapper and integration", "Rest of core", "Total"]


def hierarchy(path):
    """{module: {column: value}}, using the total row of each module."""
    rows, header = {}, None
    for line in open(path):
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if line.startswith("|") and cells[0] == "Instance":
            header = cells
        elif line.startswith("|") and header and not cells[0].startswith("("):
            if int(cells[header.index("URAM")]):
                raise Failed("UltraRAM was used")
            rows.setdefault(cells[1], {n: int(cells[header.index(c)]) for n, c in COLUMNS.items()})
    rows["mkCore"] = next(v for k, v in rows.items() if k == "(top)")
    return rows


def wns(path):
    lines = path.read_text().splitlines()
    i = next(n for n, x in enumerate(lines) if x.split()[:1] == ["WNS(ns)"])
    return float(lines[i + 2].split()[0])


def results():
    data, why = {}, {}
    for b in BUILDS:
        status = HERE / "builds" / b / "status.txt"
        why[b] = status.read_text().strip() if status.exists() else "not run"
        if why[b] == "PASS":
            data[b] = hierarchy(HERE / "builds" / b / "reports" / "utilization_hier.rpt")
    rows = []
    for b in BUILDS:
        split = {}
        if b in data and "stock" in data:
            zero = dict.fromkeys(COLUMNS, 0)
            total, stock = data[b]["mkCore"], data["stock"]["mkCore"]
            line, merge = data[b].get("mkLine", zero), data[b].get("mkMerge", zero)
            split = {"Line buffer": line, "Merge unit": merge, "Rest of core": stock, "Total": total,
                     "Wrapper and integration":
                         {c: total[c] - stock[c] - line[c] - merge[c] for c in COLUMNS}}
        for part in PARTS:
            r = {"build": b, "part": part, **split.get(part, dict.fromkeys(COLUMNS, "")), "WNS_ns": "",
                 "status": why[b]}
            if part == "Total" and split:
                r["WNS_ns"] = wns(HERE / "builds" / b / "reports" / "timing_summary.rpt")
            rows.append(r)
    with open(HERE / "results.csv", "w", newline="") as f:
        w = csv.DictWriter(f, ["build", "part", *COLUMNS, "WNS_ns", "status"], lineterminator="\n")
        w.writeheader()
        w.writerows(rows)
    head = ["Build", "Part", *COLUMNS, "WNS (ns)"]
    names = {"stock": "Stock", "fixed": "Fixed", "reconf": "Reconfigurable"}
    table = ["| " + " | ".join(head) + " |", "|---|---|" + "---:|" * (len(head) - 2)]
    for r in rows:
        cells = [names[r["build"]], r["part"], *(r[c] for c in COLUMNS), r["WNS_ns"]]
        table.append("| " + " | ".join(f"{c:,}" if isinstance(c, int) else str(c) for c in cells) + " |")
    report = HERE / "REPORT.md"
    before, rest = report.read_text().split("<!-- results -->\n", 1)
    after = rest.split("<!-- end of results -->", 1)[1]
    report.write_text(before + "<!-- results -->\n" + "\n".join(table) + "\n<!-- end of results -->" + after)
    for r in rows:
        print(*r.values(), sep=",")
    # The two terms of "Wrapper and integration".
    for b in ("fixed", "reconf"):
        if b in data and "stock" in data:
            box = data[b]["mkWindowBuffer"]
            print(f"{b}: mkWindowBuffer row", box, "| rest of the core minus stock",
                  {c: data[b]["mkCore"][c] - box[c] - data["stock"]["mkCore"][c] for c in COLUMNS})


def main():
    if len(sys.argv) < 2 or sys.argv[1] not in ("validate", "synth", "results"):
        sys.exit(__doc__)
    if sys.argv[1] == "results":
        return results()
    bad = 0
    for b in sys.argv[2:] or BUILDS:
        print(f"=== {sys.argv[1]} {b}", flush=True)
        (HERE / "builds" / b).mkdir(parents=True, exist_ok=True)
        try:
            {"validate": validate, "synth": synth}[sys.argv[1]](b)
        except (Failed, subprocess.TimeoutExpired) as e:
            print(f"FAIL {b}: {e}", flush=True)
            f = HERE / "builds" / b / ("validation.txt" if sys.argv[1] == "validate" else "status.txt")
            text = (f.read_text() if f.exists() and sys.argv[1] == "validate" else "")
            f.write_text(text + "FAIL: " + str(e).splitlines()[0] + "\n")
            bad = 1
    return bad


if __name__ == "__main__":
    sys.exit(main())
