#!/usr/bin/env python3
"""Simulate generated mkHardware Verilog in xsim. Exits nonzero on failure."""
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PYTHON = os.environ.get("PYTHON", "python3.11")
# (K, P, IC, fixed): the required point, P < K, the straddling fill, P = 1
CASES = [(3, 8, 16, 0), (9, 8, 16, 0), (7, 4, 16, 0), (5, 1, 16, 0), (9, 8, 16, 1),
         (3, 2, 16, 1), (7, 4, 16, 1)]


def run(cmd, cwd):
    r = subprocess.run(cmd, cwd=cwd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if r.returncode:
        raise RuntimeError(" ".join(cmd) + "\n" + r.stdout[-3000:])
    return r.stdout


def main():
    if not shutil.which("xvlog"):
        sys.exit("xvlog is not in PATH: source the Vivado settings first")
    failed = 0
    only_fixed = "--fixed" in sys.argv[1:]
    for k, p, ic, fixed in [c for c in CASES if c[3] or not only_fixed]:
        d = ROOT / "build" / "smoke" / f"{k}_{p}_{fixed}"
        try:
            run(["make", "verilog", f"K={k}", f"P={p}", f"IC={ic}", "D=8", f"FIXED={fixed}",
                 f"OUT={d}", f"PYTHON={PYTHON}"], ROOT)
            files = (d / "files.f").read_text().split()
            warn = run(["xvlog", *files, str(ROOT / "tb" / "smoke_hw.v")], d)
            run(["xelab", "smoke_hw", "-s", "smoke", "-generic_top", f"K={k}", "-generic_top",
                 f"P={p}", "-generic_top", f"IC={ic}"], d)
            out = run(["xsim", "smoke", "-R"], d)
            line = next(x for x in out.splitlines() if x.startswith("SMOKE "))
            ok = "SMOKE_PASS" in out and "WARNING" not in warn
        except (RuntimeError, StopIteration) as e:
            line, ok = str(e), False
        failed += not ok
        print("PASS" if ok else "FAIL", "fixed" if fixed else "configurable", line, flush=True)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
