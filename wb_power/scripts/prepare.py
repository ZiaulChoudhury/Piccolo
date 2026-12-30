#!/usr/bin/env python3
"""Copy the validated RTL of a wb_reconf build and add keep_hierarchy, as run.py does.
usage: prepare.py <build dir under wb_reconf/builds or wb_power> <dest dir>"""
import hashlib, re, shutil, sys
from pathlib import Path
src, dest = Path(sys.argv[1]), Path(sys.argv[2])
build = src.name
KEEP = '(* keep_hierarchy = "yes" *) '
XDC = "create_clock -period 10.000 -name CLK [get_ports CLK]\n"
if dest.exists(): shutil.rmtree(dest)
dest.mkdir(parents=True)
listed = re.findall(r"^(\w{64})  rtl/(\S+)$", (src / "manifest.txt").read_text(), re.M)
assert listed, "empty manifest"
edits = 0
for digest, name in listed:
    data = (src / "rtl" / name).read_bytes()
    assert hashlib.sha256(data).hexdigest() == digest, name
    text, n = re.subn(r"^  ((?:mkWindowBuffer|mkLine|mkMerge) \w+\()", rf"  {KEEP}\1",
                      data.decode(), flags=re.M)
    edits += n
    (dest / name).write_text(text)
expect = 0 if build == "stock" else 3
assert edits == expect, (build, edits)
(dest / "constraints.xdc").write_text(XDC)
print(build, "prepared,", edits, "keep_hierarchy attributes")
