#!/usr/bin/env python3
"""Show that the RTL behind every result is the RTL of the committed sources.

    python3 wb_area/verify.py [3_4 9_64 ...]      (default: all 16)

Needs bsc, not Vivado or a simulator. For every entry it generates and compiles
everything again and compares SHA-256 with manifest.txt, which was written before
synthesis:

  sources   linebuffer.bsv and merger.bsv are the files in wb_area/src, the same
            for every entry; params.bsvh is what gen_clean.py writes
  verilog   bsc gives the same mkLine.v and mkMerge.v again
  library   BRAM2.v is the file the Piccolo build uses
  wrapper   wb_synth_top.v, files.f and constraints.xdc are what gen_top.py writes
  soc       (3,4) only: mkLine.v, mkMerge.v and BRAM2.v are the files that ran
            inside Piccolo (soc_validation.txt)
  kept      Verilog committed in rtl/ is what the manifest names
"""
import shutil
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import flow
from results import ENTRIES


def verify(tag):
    k, p = map(int, tag.split("_"))
    entry, work = flow.HERE / "entries" / tag, flow.HERE / "build" / "verify" / tag
    kept = {}
    for line in (entry / "manifest.txt").read_text().splitlines():
        t = line.split()
        if len(t) == 2 and len(t[0]) == 64:
            kept[t[1]] = t[0]
    shutil.rmtree(work, ignore_errors=True)
    args = (k, p, "--width", flow.WIDTH, "--out")
    flow.sh([sys.executable, flow.HERE / "gen_clean.py", *args, work / "src"], flow.REPO)
    flow.sh([sys.executable, flow.HERE / "gen_top.py", *args, work], flow.REPO)
    flow.compile_rtl(work / "src", work / "bsc", k, p, False)

    def same(*pairs):
        return all(kept.get(name) == flow.sha(path) for name, path in pairs)

    result = {
        "sources": same(("src/params.bsvh", work / "src" / "params.bsvh"),
                        *((f"src/{f}", flow.HERE / "src" / f)
                          for f in ("linebuffer.bsv", "merger.bsv"))),
        "verilog": same(*((f"rtl/{f}", work / "bsc" / f) for f in ("mkLine.v", "mkMerge.v"))),
        "library": same(("rtl/BRAM2.v", flow.LIB / "BRAM2.v")),
        "wrapper": same(*((f, work / f) for f in
                          ("rtl/wb_synth_top.v", "files.f", "constraints.xdc"))),
    }
    if (k, p) == (3, 4):
        log = (entry / "soc_validation.txt").read_text()
        result["soc"] = "SOC VALIDATION PASS" in log and all(
            f"{kept['rtl/' + f]}  {f}" in log for f in flow.CORE)
    if tag in ("3_4", "9_64"):
        result["kept"] = same(*((f"rtl/{f}", entry / "rtl" / f)
                                for f in (*flow.CORE, "wb_synth_top.v")))
    ok = all(result.values())
    print("SAME     " if ok else "DIFFERENT", f"K={k} P={p}:",
          ", ".join(n if v else f"{n} DIFFERS" for n, v in result.items()), flush=True)
    return ok


def main():
    tags = sys.argv[1:] or [f"{k}_{p}" for k, p in ENTRIES]
    with ThreadPoolExecutor(4) as ex:
        results = list(ex.map(verify, tags))
    print(f"{sum(results)} of {len(results)} entries: the synthesized RTL is the RTL of the "
          "committed sources")
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main())
