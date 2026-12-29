#!/usr/bin/env python3
"""Generate, validate, wrap and synthesize one entry.

    python3 wb_area/flow.py K P [--no-synth]
    python3 wb_area/flow.py K P --done      exit 0 if there is nothing to do

K=3 P=4 takes mkLine.v, mkMerge.v and the library module from the Piccolo build
that soc_validate.sh ran. The standalone compile must give the same Verilog,
ignoring comments. The other entries take them from the standalone compile.

Nothing is synthesized unless every check before it passed. Everything the entry
keeps is under entries/K_P; scratch files are under build/K_P.
"""
import argparse
import filecmp
import hashlib
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent
WIDTH = 2048
PART = "xcvu9p-flga2104-2L-e"
SOC_RTL = HERE / "build" / "soc_rtl"
LIB = REPO / "src_bsc_lib_RTL"          # the library Verilog the SoC build uses
CORE = ["BRAM2.v", "mkLine.v", "mkMerge.v"]

# BSC_COMPILATION_FLAGS of the SoC build (builds/Resources/Include_Common.mk).
# -show-schedule only adds a report.
BSC_FLAGS = """-keep-fires -aggressive-conditions -no-warn-action-shadowing
  -no-show-timestamps -check-assert -suppress-warnings G0020 +RTS -K2000M -RTS
  -show-range-conflict -show-schedule -steps-max-intervals 1600000""".split()

sys.path[:0] = [str(HERE), str(HERE / "tb")]
import check        # noqa: E402
import gen_top      # noqa: E402


class Failed(Exception):
    pass


def sh(cmd, cwd, log=None, timeout=None):
    env = {k: v for k, v in os.environ.items() if k != "ARGV0"}
    r = subprocess.run([str(c) for c in cmd], cwd=cwd, text=True, env=env, timeout=timeout,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if log:
        log.write_text(r.stdout)
    if r.returncode:
        tail = "\n".join(r.stdout.splitlines()[-25:])
        raise Failed(f"{Path(str(cmd[0])).name} exited with {r.returncode}\n{tail}")
    return r.stdout


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def code(path):
    """Verilog text without comments and blank lines."""
    text = re.sub(r"//.*", "", re.sub(r"/\*.*?\*/", "", path.read_text(), flags=re.S))
    return [line.split() for line in text.splitlines() if line.strip()]


def compile_rtl(src, work, k, p, stall):
    """Compile the generated sources and the testbench to Verilog."""
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True, exist_ok=True)
    for f in src.iterdir():
        shutil.copyfile(f, work / f.name)
    shutil.copyfile(HERE / "tb" / "TbLineMerge.bsv", work / "TbLineMerge.bsv")
    (work / "tb_config.bsvh").write_text(check.config(k, p, stall))
    out = sh(["bsc", "-u", "-elab", "-verilog", *BSC_FLAGS, "-cpp", "-Xcpp", "-I.",
              "TbLineMerge.bsv"], work, work / "bsc.txt")
    # A rule of the buffer that cannot fire, or that another one blocks.
    if "can never fire" in out:
        raise Failed("bsc: a rule can never fire")
    for m in ("mkLine", "mkMerge"):
        if re.search(r"^Blocking rules: (?!\(none\))", (work / f"{m}.sched").read_text(), re.M):
            raise Failed(f"{m}: a rule or method blocks another")


def simulate(work, rtl, k, p, stall):
    """Run the testbench on the Verilog in rtl. Uninitialized state is random."""
    flags = ["--cc", "--exe", "--build", "--no-timing", "-j", "4", "-O3",
             "--x-initial", "unique", "--x-assign", "unique", "-Wno-fatal", "-Wno-lint",
             "-Wno-style", "-DBSV_NO_INITIAL_BLOCKS", "--top-module", "mkTbLineMerge",
             "--Mdir", "obj", "-o", "sim"]
    if os.environ.get("LDFLAGS"):
        flags += ["-LDFLAGS", os.environ["LDFLAGS"]]
    sh(["verilator", *flags, "mkTbLineMerge.v", *(rtl / f for f in CORE),
        HERE / "tb" / "sim_main.cpp"], work, work / "verilator.txt")
    out = sh(["obj/sim", "+verilator+rand+reset+2", "+verilator+seed+7"], work, work / "sim.txt")
    errors, summary = check.check(work / "tb.log", k, p, WIDTH, stall)
    if "TIMEOUT" in out:
        errors.insert(0, "timeout")
    (work / "tb.log").unlink()
    shutil.rmtree(work / "obj", ignore_errors=True)     # NFS may still hold a file
    line = (f"{'FAIL' if errors else 'PASS'} standalone "
            f"{'random stalls' if stall else 'free-running'}: {summary}")
    if errors:
        raise Failed("\n  ".join([line, *errors[:8]]))
    return line


def inspect(rtl, k, p):
    """The checks of the brief on the Verilog text."""
    line, merge = (rtl / "mkLine.v").read_text(), (rtl / "mkMerge.v").read_text()
    width = int(re.search(r"\.DATA_WIDTH\(32'd(\d+)\)", line)[1])
    depth = int(re.search(r"\.MEMSIZE\(\d+'d(\d+)\)", line)[1])
    beat = int(re.search(r"output \[(\d+) : 0\] get_beat", merge)[1]) + 1
    if (width, depth, beat) != ((k - 1) * 8, WIDTH, k * k * 8 * p):
        raise Failed(f"memory {width} x {depth}, beat {beat} bits")
    regs = {}
    for name, text in (("mkLine", line), ("mkMerge", merge)):
        if re.search(r"(?<!\w)\$f?(display|write)\b", text):
            raise Failed(f"{name} still prints")
        regs[name] = {n: int(hi or 0) + 1 for hi, n in
                      re.findall(r"^  reg (?:\[(\d+) : 0\] )?(\w+);", text, re.M)}
    left = {n: b for m in regs for n, b in regs[m].items() if not n.startswith("coax_")}
    if set(left) != {"cx", "inQ_data", "inQ_valid", "sweep", "beat_valid"}:
        raise Failed(f"unexpected registers: {sorted(left)}")
    return (f"PASS structure: memory {width} x {depth}, beat {beat} bits, registers "
            + ", ".join(f"{m} {sum(r.values())}" for m, r in regs.items()))


def smoke(entry, work):
    """Simulate the wrapped top in xsim, where unwritten state is X."""
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True, exist_ok=True)
    files = [entry / f for f in (entry / "files.f").read_text().split()]
    sh(["xvlog", "-d", "BSV_NO_INITIAL_BLOCKS", *files, HERE / "tb" / "smoke_top.v"], work)
    sh(["xelab", "smoke_top", "-s", "smoke"], work)
    out = sh(["xsim", "smoke", "-R"], work, work / "xsim.txt")
    line = next((x for x in out.splitlines() if x.startswith("SMOKE ")), "no result")
    n = [int(x) for x in re.findall(r"\d+", line)]
    if len(n) != 7 or n[1] < 2000 or n[2] or min(n[3:]) < n[1] // 4:
        raise Failed(f"smoke test: {line}")
    # No two input bits equal or inverted.
    rows = [bin(int(x, 16) | 1 << 4 * len(x.strip()))[3:] for x in open(work / "source.txt")]
    bits = {"".join(c) for c in zip(*rows)}
    flip = str.maketrans("01", "10")
    if len(bits) != len(rows[0]) or any(b.translate(flip) in bits for b in bits):
        raise Failed("smoke test: two input bits are equal or inverted copies")
    return f"PASS wrapper: {line[6:]}, {len(bits)} independent input bits"


def write_manifest(entry, k, p, origin):
    lines = [f"K={k} P={p} W={WIDTH}", f"mkLine.v, mkMerge.v, BRAM2.v: {origin}",
             "SHA-256:"]
    for f in sorted([*(entry / "src").iterdir(), *(entry / "rtl").iterdir(),
                     entry / "files.f", entry / "constraints.xdc"]):
        lines.append(f"{sha(f)}  {f.relative_to(entry)}")
    (entry / "manifest.txt").write_text("\n".join(lines) + "\n")


def done(k, p):
    """Synthesized already, from the sources the generators write now."""
    entry, new = HERE / "entries" / f"{k}_{p}", HERE / "build" / f"{k}_{p}" / "now"
    status, manifest = entry / "status.txt", entry / "manifest.txt"
    if not (status.exists() and manifest.exists() and status.read_text() == "PASS\n"):
        return False
    shutil.rmtree(new, ignore_errors=True)
    sh([sys.executable, HERE / "gen_clean.py", k, p, "--width", WIDTH, "--out", new / "src"], REPO)
    sh([sys.executable, HERE / "gen_top.py", k, p, "--width", WIDTH, "--out", new], REPO)
    kept = manifest.read_text().splitlines()
    return all(f"{sha(f)}  {f.relative_to(new)}" in kept for f in new.rglob("*") if f.is_file())


def run(k, p, soc, synth):
    entry, build = HERE / "entries" / f"{k}_{p}", HERE / "build" / f"{k}_{p}"
    src, rtl = entry / "src", entry / "rtl"
    report = []

    def note(line):
        report.append(line)
        print(line, flush=True)

    for d in (src, rtl, entry / "reports"):
        shutil.rmtree(d, ignore_errors=True)
    for f in ("status.txt", "validation.txt", "manifest.txt"):
        (entry / f).unlink(missing_ok=True)
    try:
        sh([sys.executable, HERE / "gen_clean.py", k, p, "--width", WIDTH, "--out", src], REPO)
        rtl.mkdir(parents=True)
        compile_rtl(src, build / "free", k, p, False)
        if soc:
            log = (entry / "soc_validation.txt").read_text()
            if "SOC VALIDATION PASS" not in log:
                raise Failed("no passing SoC validation")
            for f in ("params.bsvh", "linebuffer.bsv", "merger.bsv"):
                if f"{sha(src / f)}  {f}" not in log:
                    raise Failed(f"the SoC validation used another {f}")
            for f in CORE:
                shutil.copyfile(SOC_RTL / f, rtl / f)
                if f"{sha(rtl / f)}  {f}" not in log:
                    raise Failed(f"{f} is not the file the SoC run used")
            for f in ("mkLine.v", "mkMerge.v"):
                if code(rtl / f) != code(build / "free" / f):
                    raise Failed(f"{f}: SoC build and standalone compile differ")
            note("PASS SoC: see soc_validation.txt")
            note("PASS standalone compile gives the same mkLine.v and mkMerge.v, ignoring comments")
        else:
            shutil.copyfile(LIB / "BRAM2.v", rtl / "BRAM2.v")
            for f in ("mkLine.v", "mkMerge.v"):
                shutil.copyfile(build / "free" / f, rtl / f)
        note(inspect(rtl, k, p))
        note(simulate(build / "free", rtl, k, p, False))
        compile_rtl(src, build / "stall", k, p, True)
        for f in ("mkLine.v", "mkMerge.v"):
            if not filecmp.cmp(build / "stall" / f, build / "free" / f, shallow=False):
                raise Failed(f"{f} depends on the testbench")
        note(simulate(build / "stall", rtl, k, p, True))
        gen_top.check_no_cancel(k, p)
        sh([sys.executable, HERE / "gen_top.py", k, p, "--width", WIDTH, "--out", entry], REPO)
        note(smoke(entry, build / "smoke"))
        write_manifest(entry, k, p, "copied from the validated Piccolo build" if soc
                       else "compiled with the bsc flags of the Piccolo build")
        (entry / "validation.txt").write_text("\n".join(report) + "\n")
        if not synth:
            return True
        before = {f: sha(rtl / f) for f in CORE}
        t = time.time()
        d = build / "synth"
        shutil.rmtree(d, ignore_errors=True)
        d.mkdir(parents=True, exist_ok=True)
        out = sh(["vivado", "-mode", "batch", "-nojournal", "-nolog", "-source", HERE / "synth.tcl",
                  "-tclargs", entry, PART], d, d / "vivado.txt", timeout=6 * 3600)
        if "SYNTH_DONE" not in out:
            raise Failed("synthesis did not finish")
        if before != {f: sha(rtl / f) for f in CORE}:
            raise Failed("the RTL changed during synthesis")
        # Kept: each distinct warning once, without paths and bus indices.
        warnings = {re.sub(r"(Port \w+)\[\d+\]", r"\1", x).replace(f"{REPO}/", "")
                    for x in out.splitlines() if re.match(r"(CRITICAL )?WARNING|ERROR", x)}
        (entry / "reports" / "vivado_warnings.txt").write_text("\n".join(sorted(warnings)) + "\n")
        (entry / "status.txt").write_text("PASS\n")
        print(f"PASS synthesis in {time.time() - t:.0f} s", flush=True)
        return True
    except (Failed, subprocess.TimeoutExpired, OSError) as e:
        reason = str(e)
        print(f"FAIL K={k} P={p}: {reason}", flush=True)
        entry.mkdir(parents=True, exist_ok=True)
        (entry / "validation.txt").write_text("\n".join([*report, "FAIL " + reason]) + "\n")
        (entry / "status.txt").write_text("FAIL: " + reason.splitlines()[0] + "\n")
        return False


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("K", type=int)
    ap.add_argument("P", type=int)
    ap.add_argument("--no-synth", action="store_true")
    ap.add_argument("--done", action="store_true")
    a = ap.parse_args()
    if a.done:
        return 0 if done(a.K, a.P) else 1
    print(f"=== K={a.K} P={a.P} W={WIDTH}", flush=True)
    return 0 if run(a.K, a.P, (a.K, a.P) == (3, 4), not a.no_synth) else 1


if __name__ == "__main__":
    sys.exit(main())
