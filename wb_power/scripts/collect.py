#!/usr/bin/env python3
"""Copy mkCore and everything below it, as collect() in wb_reconf/run.py does.
usage: collect.py <dest build dir>"""
import hashlib, re, shutil, sys
from pathlib import Path
DIRS = (Path("builds/RV32ACIMU_Piccolo_verilator/Verilog_RTL"), Path("src_bsc_lib_RTL"))
dest = Path(sys.argv[1]); rtl = dest / "rtl"
shutil.rmtree(rtl, ignore_errors=True); rtl.mkdir(parents=True)
todo, done = ["mkCore"], set()
while todo:
    m = todo.pop()
    if m in done: continue
    done.add(m)
    f = next(d / f"{m}.v" for d in DIRS if (d / f"{m}.v").exists())
    shutil.copyfile(f, rtl / f.name)
    todo += re.findall(r"^  (\w+) (?:#\([^;]*?\)\s*)?\w+\(\.", f.read_text(), re.M)
(dest / "manifest.txt").write_text("".join(
    f"{hashlib.sha256(f.read_bytes()).hexdigest()}  rtl/{f.name}\n" for f in sorted(rtl.glob("*.v"))))
print(len(done), "files in", rtl)
