#!/usr/bin/env python3
"""Turn bsc output into a self-contained Verilog folder and check it.

    python3.11 gen/finish_verilog.py DIR K P IC D [--fixed]

Adds keep_hierarchy to the mkCore, mkLine and mkMerge instances, copies the
Bluespec library modules in use, writes files.f, constraints.xdc and
manifest.txt, and fails if
  - bsc reported an error or a warning that is not in ALLOWED,
  - any register, FIFO or memory in the core differs from the inventory,
  - the overlap memory is not exactly (K-1)*D by IC,
  - the mkHardware pins differ from PINS.
"""
import argparse
import re
import shutil
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from gen_core import clog2        # noqa: E402

OWN = ("mkHardware", "mkCore", "mkLine", "mkMerge")
PINS = {"CLK": ("input", 1), "RST_N": ("input", 1), "out_sig": ("output", 4),
        "cfg_valid": ("input", 1), "cfg_sel": ("input", 2), "cfg_data": ("input", 16)}
ALLOWED = {
    "G0117": "start overrides put when both are called in one cycle, which is the intent",
    "G0024": "bsc notes that a large rule took many steps to elaborate",
}


def inventory(k, p, ic, d, fixed):
    """Every register the core may contain: {module: {name: bits}}."""
    s, pb, cb = clog2(k), clog2(p + 1), clog2(ic)
    line = dict(running=1, col=cb, stored=s, s1_valid=1, s1_strip=p * d, s1_col=cb,
                s1_stored=s, s1_lanes=pb, s1_emit=1)
    merge = dict(lanes=pb, valid=1, **{f"win_{i}": k * k * d for i in range(p)})
    if not fixed:
        line.update(km1=s, p=pb, last_col=cb)
        merge.update(k=clog2(k + 1))
    return {"mkLine": line, "mkMerge": merge, "mkCore": {}}


def registers(text):
    pat = re.compile(r"// register (\S+)\n\s*reg\s+(?:\[(\d+) : 0\]\s+)?(\S+);")
    return {n: int(hi or 0) + 1 for _, hi, n in pat.findall(text)}


def instances(text):
    return re.findall(r"^  (\w+) (?:#\(.*?\)\s*)?(\w+)\(\.", text, re.M | re.S)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dir", type=Path)
    for n in ("K", "P", "IC", "D"):
        ap.add_argument(n, type=int)
    ap.add_argument("--fixed", action="store_true")
    a = ap.parse_args()
    out, errors = a.dir, []

    log = (out / "bsc_log.md").read_text()
    errors += re.findall(r"^Error.*", log, re.M)
    codes = re.findall(r"^Warning:.*\(([A-Z]\d+)\)", log, re.M)
    errors += [f"unexpected bsc warning {c}" for c in set(codes) - set(ALLOWED)]

    missing = [m for m in OWN if not (out / f"{m}.v").exists()]
    if missing:
        sys.exit("FAIL not generated: " + ", ".join(missing) + "\n" + "\n".join(errors))

    text = {m: (out / f"{m}.v").read_text() for m in OWN}
    for parent, child in (("mkHardware", "mkCore"), ("mkCore", "mkLine"), ("mkCore", "mkMerge")):
        new, n = re.subn(rf"^(  )(?:\(\* keep_hierarchy = \"yes\" \*\) )?({child} \w+\()",
                         r'\1(* keep_hierarchy = "yes" *) \2', text[parent], flags=re.M)
        if n != 1:
            errors.append(f"{n} instances of {child} in {parent}")
        text[parent] = new
        (out / f"{parent}.v").write_text(new)

    want = inventory(a.K, a.P, a.IC, a.D, a.fixed)
    used = set()
    for m in OWN:
        plain = text[m].replace('(* keep_hierarchy = "yes" *) ', "")
        kinds = [x for x in instances(plain) if x[0] not in OWN]
        used |= {x[0] for x in kinds}
        if m not in want:
            continue
        have = registers(text[m])
        for n in sorted(set(have) | set(want[m])):
            if have.get(n) != want[m].get(n):
                errors.append(f"{m}.{n}: {have.get(n)} bits, inventory says {want[m].get(n)}")
        allowed = [("BRAM2", "mem")] if m == "mkLine" else []
        if kinds != allowed:
            errors.append(f"{m} instantiates {kinds}, inventory says {allowed}")
        if re.search(r"(?<![\w$])\$(display|write|fwrite)\b", text[m]):
            errors.append(f"{m} prints")

    par = dict(re.findall(r"\.(\w+)\(\d+'d(\d+)\)", text["mkLine"].split("BRAM2 #(")[1].split("mem(")[0]))
    if (int(par["DATA_WIDTH"]), int(par["MEMSIZE"])) != ((a.K - 1) * a.D, a.IC):
        errors.append(f"overlap memory is {par}")

    pins = {n: (dirn, int(hi or 0) + 1) for dirn, hi, n in
            re.findall(r"^  (input|output)\s+(?:\[(\d+) : 0\] )?(\w+);", text["mkHardware"], re.M)}
    if pins != PINS:
        errors.append(f"pins are {pins}")

    lib = Path(shutil.which("bsc")).resolve()
    lib = next((q / "lib" / "Verilog" for q in lib.parents if (q / "lib" / "Verilog").is_dir()), None)
    for m in sorted(used):
        shutil.copyfile(lib / f"{m}.v", out / f"{m}.v")
    (out / "files.f").write_text("".join(f"{m}.v\n" for m in sorted(used) + list(OWN)[::-1]))
    (out / "constraints.xdc").write_text("create_clock -period 5.000 -name CLK [get_ports CLK]\n")
    (out / "manifest.txt").write_text(
        f"K_MAX={a.K}\nP_MAX={a.P}\nIC_MAX={a.IC}\nD={a.D}\n"
        f"mode={'fixed' if a.fixed else 'configurable'}\n"
        "top=mkHardware\ncore_instance=core\nline_instance=core/ln\nmerge_instance=core/mg\n"
        f"clock=CLK\nreset=RST_N\nreset_polarity=active_low\n"
        f"memory_instance=core/ln/mem\nmemory_width={(a.K - 1) * a.D}\nmemory_depth={a.IC}\n"
        f"window_register_bits={a.P * a.K * a.K * a.D}\n")
    for f in list(out.glob("*.bo")) + list(out.glob("*.sched")):
        f.unlink()

    bits = {m: sum(r.values()) for m, r in want.items()}
    print(("FAIL " if errors else "PASS ") + f"{out.name}: registers mkLine={bits['mkLine']} "
          f"mkMerge={bits['mkMerge']}, memory {(a.K - 1) * a.D}x{a.IC}")
    for e in errors[:10]:
        print("  " + e)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
