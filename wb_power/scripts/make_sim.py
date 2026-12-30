#!/usr/bin/env python3
"""Assemble one xsim run folder. Run from the repository root.
usage: make_sim.py <run dir> <rtl dir of the core | netlist file>
The run dir must already hold Mem.hex and symbol_table.txt."""
import re, shutil, sys
from pathlib import Path

SOC = Path("builds/RV32ACIMU_Piccolo_verilator/Verilog_RTL")
LIB = Path("src_bsc_lib_RTL")
run, core = Path(sys.argv[1]), Path(sys.argv[2])
src = run / "src"
shutil.rmtree(src, ignore_errors=True)
src.mkdir(parents=True)

sym = {k: int(v, 16) for k, v in (l.split() for l in (run / "symbol_table.txt").read_text().splitlines())}
marker = sym["power_marker"]
assert marker % 32 == 0, hex(marker)

def sub(text, pattern, repl):
    new, n = re.subn(pattern, repl, text)
    assert n == 1, (pattern, n)
    return new

# The SoC around mkCore, from the committed Verilog. mkCore itself is not taken.
todo, done = ["mkTop_HW_Side"], set()
while todo:
    m = todo.pop()
    if m in done or m == "mkCore":
        continue
    done.add(m)
    f = next(d / f"{m}.v" for d in (SOC, LIB) if (d / f"{m}.v").exists())
    t = f.read_text()
    todo += re.findall(r"^  (\w+) (?:#\([^;]*?\)\s*)?\w+\(\.", t, re.M)
    if m == "mkTop_HW_Side":      # replace the four C imports, so no DPI library is needed
        t = sub(t, r'\$imported_c_start_timing\(.*?\);', ';')
        t = sub(t, r'\$imported_c_end_timing\(.*?\);', ';')
        t = sub(t, r'\$imported_c_trygetchar\(.*?\)', "8'd0")
        t = sub(t, r'\$imported_c_get_symbol_val\("tohost"\)', f"64'h{sym['tohost']:x}")
        t = sub(t, r'\$test\$plusargs\("tohost"\)', "1'b1")
        assert "$imported_" not in t
    if m == "mkMem_Model":        # 1 MB instead of 256 MB, for simulation only
        t = sub(t, r"\.hi\(64'd8388607\)", ".hi(64'd32767)")
    (src / f"{m}.v").write_text(t)

if core.is_dir():
    for f in core.glob("*.v"):
        if not (src / f.name).exists():
            shutil.copyfile(f, src / f.name)
else:
    # The netlist has its own FIFO2, FIFO20, ... with other ports than the library
    # modules of the SoC around it. Prefix its modules. Instance names stay, so the
    # activity paths do not change.
    lines = core.read_text().split("\n")
    names = {m[1] for m in (re.match(r"module (\w+)", l) for l in lines) if m} - {"mkCore", "glbl"}
    defs = uses = 0
    for i, l in enumerate(lines):
        m = re.match(r"(module |  )(\w+)\b(.*)", l)
        if m and m[2] in names:
            lines[i] = f"{m[1]}net_{m[2]}{m[3]}"
            defs += m[1] == "module "
            uses += m[1] != "module "
    assert defs == len(names) and uses >= defs, (defs, uses, len(names))
    (src / "mkCore_funcsim.v").write_text("\n".join(lines))

tb = Path("wb_power/sim/tb.v").read_text()
(src / "tb.v").write_text(sub(tb, r"MARKER_WORD_VALUE", f"64'd{(marker - 0x80000000) // 32}"))
print(run, "ready,", len(list(src.glob('*.v'))), "files")
