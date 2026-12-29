#!/usr/bin/env python3
"""Plant faults in mkLine.v and mkMerge.v and check that the standalone test fails.

    python3 wb_area/tb/planted_faults.py

Works on copies under wb_area/build. Every fault must be caught by at least one of
the two runs of an entry (free-running, random stalls), and the unmodified Verilog
must pass both.
"""
import re
import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import flow     # noqa: E402

FAULTS = {      # name: (file, pattern, replacement)
    "one overlap bit wrong in the last column":
        ("mkLine.v", r"assign mem\$DIA = (.*?) ;", r"assign mem$DIA = {\1} ^ (cx == 11'd2047) ;"),
    "overlap FIFO one column short":
        ("mkLine.v", r"cx == 11'd2047\) \? 11'd0", "cx == 11'd2046) ? 11'd0"),
    "overlap word read one column late":
        ("mkLine.v", r"assign mem\$ADDRB = .*?;", "assign mem$ADDRB = cx ;"),
    "first beat of a band one column early":
        ("mkMerge.v", r"cx >= 11'd(\d+)", lambda m: f"cx >= 11'd{int(m[1]) - 1}"),
    "waiting beat overwritten (needs a stall)":
        ("mkMerge.v", r"assign RDY_put = .*?;", "assign RDY_put = 1'b1 ;"),
    "waiting strip overwritten (needs a stall)":
        ("mkLine.v", r"assign RDY_put = .*?;", "assign RDY_put = 1'b1 ;"),
}


def main():
    bad = 0
    for k, p in ((3, 4), (7, 4)):
        base = flow.HERE / "build" / "faults" / f"{k}_{p}"
        shutil.rmtree(base, ignore_errors=True)
        flow.sh([sys.executable, flow.HERE / "gen_clean.py", k, p, "--width", flow.WIDTH,
                 "--out", base / "src"], flow.REPO)
        for stall in (False, True):
            flow.compile_rtl(base / "src", base / str(stall), k, p, stall)
        for name, (file, pattern, new) in {"no fault": (None, "", ""), **FAULTS}.items():
            rtl, res = base / "rtl", []
            rtl.mkdir(exist_ok=True)
            shutil.copyfile(flow.LIB / "BRAM2.v", rtl / "BRAM2.v")
            for f in ("mkLine.v", "mkMerge.v"):
                text = (base / "False" / f).read_text()
                if f == file:
                    text, n = re.subn(pattern, new, text, count=1)
                    assert n == 1, name
                (rtl / f).write_text(text)
            for stall in (False, True):
                try:
                    flow.simulate(base / str(stall), rtl, k, p, stall)
                    res.append("passes")
                except flow.Failed as e:
                    res.append("caught, " + str(e).splitlines()[1].strip())
            ok = res == ["passes"] * 2 if file is None else res != ["passes"] * 2
            bad += not ok
            print(f"{'OK ' if ok else 'BAD'} K={k} P={p} {name}\n"
                  f"      free-running:  {res[0]}\n      random stalls: {res[1]}", flush=True)
    print("FAIL" if bad else "PASS: every planted fault is caught, and the real Verilog passes")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
