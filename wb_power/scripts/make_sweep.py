#!/usr/bin/env python3
"""Sources and test program for one P of the optional sweep. Run from the repository root.
usage: make_sweep.py <P>"""
import re, shutil, sys
from pathlib import Path
P = int(sys.argv[1])
assert P in (16, 24, 32)
d = Path(f"wb_power/p_sweep/src_p{P}")
shutil.rmtree(d, ignore_errors=True)
shutil.copytree("wb_reconf/src", d)

def sub(t, a, b):
    assert t.count(a) == 1, a
    return t.replace(a, b)

f = d / "params.bsvh"
t = f.read_text()
for name, old, new in (("REPL", 16, P), ("REPLPADD", 24, P + 8),
                       ("MEMIN", 128, 8 * P), ("MEMOUT", 192, 8 * (P + 8))):
    t = sub(t, f"#define {name} {old}\n", f"#define {name} {new}\n")
f.write_text(t)

B = P // 8
t = Path("sdk/examples/window_poc_reconf.c").read_text()
t = sub(t, "#define P 16\n", f"#define P {P}\n")
t = sub(t, "strips[MAX_STRIPS * 2]", f"strips[MAX_STRIPS * {B}]")
t = sub(t, "__win_start(strips, 2 * W * S);", f"__win_start(strips, {B} * W * S);")
t, n = re.subn(r"            uint64_t lo = 0, hi = 0;.*?strips\[2 \* \(s \* W \+ c\) \+ 1\] = hi;\n",
    f"""            for (int h = 0; h < {B}; h++) {{
                uint64_t v = 0;
                for (i = 0; i < 8; i++)
                    v |= (uint64_t)pixel(f, s * P + 8 * h + i, c) << (8 * i);
                strips[{B} * (s * W + c) + h] = v;
            }}
""", t, flags=re.S)
assert n == 1
Path(f"wb_power/p_sweep/test_p{P}.c").write_text(t)
