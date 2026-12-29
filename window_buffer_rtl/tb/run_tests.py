#!/usr/bin/env python3
"""Functional tests of mkCore in Bluesim. Exits nonzero on any failure.

    python3.11 tb/run_tests.py [-j N] [--only NAME] [--report FILE]
"""
import argparse
import copy
import os
import random
import re
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.dont_write_bytecode = True
sys.path[:0] = [str(ROOT / "tb"), str(ROOT / "gen")]
import check                      # noqa: E402
import gen_core                   # noqa: E402
from check import Frame           # noqa: E402

# sys.executable is wrong when the terminal overrides argv[0], so name it.
PYTHON = os.environ.get("PYTHON", "python3.11")
POC = ROOT.parent / "window_poc"
BUILD = ROOT / "build" / "tests"
RTS = ["+RTS", "-K2000M", "-RTS", "-steps-max-intervals", "1600000"]


def sh(cmd, cwd):
    r = subprocess.run([str(c) for c in cmd], cwd=cwd, text=True,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if r.returncode:
        raise RuntimeError(f"{cmd[0]} failed in {cwd}\n" + r.stdout[-3000:])
    return r.stdout


def bluesim(d, top, src, path):
    common = ["-bdir", d, "-simdir", d, "-p", f"{path}:%/Libraries"]
    sh(["bsc", "-sim", "-u", "-g", top, *RTS, "-no-warn-action-shadowing", *common,
        "-cpp", "-Xcpp", f"-I{d}", src], d)
    sh(["bsc", "-sim", "-e", top, "-o", "exe_sim", *common], d)
    return sh(["./exe_sim"], d)


def frame_table(frames):
    b = lambda x: "True" if x else "False"
    rows = "\n".join(f"      {i}: Frame {{ k: {f.k}, p: {f.p}, w: {f.w}, h: {f.h}, "
                     f"stall_in: {b(f.stall_in)}, stall_out: {b(f.stall_out)} }};"
                     for i, f in enumerate(frames))
    strips = sum(f.w * (-(-f.h // f.p)) for f in frames)
    return (f"#define TB_FRAMES {len(frames)}\n#define TB_LIMIT {strips * 40 + 5000}\n"
            "function Frame fn_frame (UInt#(16) f);\n   return (case (f)\n" + rows +
            "\n      default: Frame { k: 3, p: 1, w: 4, h: 0, stall_in: False, "
            "stall_out: False };\n   endcase);\nendfunction\n")


def run_core(name, k, p, ic, frames, fixed=False):
    d = BUILD / name
    shutil.rmtree(d, ignore_errors=True)
    gen_core.generate(d, k, p, ic, 8, fixed)
    (d / "tb_frames.bsvh").write_text(frame_table(frames))
    shutil.copyfile(ROOT / "tb" / "TbCore.bsv", d / "TbCore.bsv")
    out = bluesim(d, "mkTbCore", d / "TbCore.bsv", d)
    if "TIMEOUT" in out:
        raise RuntimeError(out.strip())
    log = check.parse(d / "tb.log")
    errors, metrics = check.check(frames, *log, k, p)
    for f, m in zip(frames, metrics):
        if not (f.stall_in or f.stall_out) and (m["II_max"] != 1 or m["T_other"]):
            errors.append(f"II {m['II_max']} inside a band without stalls: {f}")
        if not (f.stall_in or f.stall_out) and m["refill_max"] > f.k - 1:
            errors.append(f"band gap {m['refill_max']} > K-1: {f}")
    return errors, metrics, log


def run_original(name, k, p, w, h):
    """Build and run the unmodified window_poc core with the fixed schedule."""
    d = BUILD / name
    shutil.rmtree(d, ignore_errors=True)
    sh([PYTHON, "-B", POC / "gen_lb_snapshot.py", w, k, p, "--height", h,
        "--tb", "fixed", "--out", d], ROOT)
    out = bluesim(d, "mkTbLineMerge", POC / "TbLineMerge.bsv", f"{d}:{POC}")
    m = re.search(r"TB_RESULT (.*)", out)
    v = {a: int(b) for a, b in (kv.split("=") for kv in m.group(1).split())}
    if v["rtl_ok"] != 1:
        raise RuntimeError("original testbench reports an error")
    return (d / "dump.txt").read_text().split(), v


def equivalence(k, p, n):
    fr = Frame(k, p, n, n)
    errors, metrics, (_, outs, _) = run_core(f"eq_new_{k}_{p}_{n}", k, p, 32, [fr])
    old, v = run_original(f"eq_old_{k}_{p}_{n}", k, p, n, n)
    new = outs.get(0, [])
    if len(old) != len(new):
        errors.append(f"original emitted {len(old)} beats, cleaned core {len(new)}")
    lanes = 0
    for i, (a, (_, mask, b)) in enumerate(zip(old, new)):
        a, b = (int(x, 16).to_bytes(k * k * p, "little") for x in (a, b))
        for j in range(p):
            if mask >> j & 1:
                lanes += 1
                if a[j * k * k:(j + 1) * k * k] != b[j * k * k:(j + 1) * k * k]:
                    errors.append(f"beat {i} lane {j} differs from the original")
    if lanes != v["wins"]:
        errors.append(f"{lanes} windows compared, original counted {v['wins']}")
    return errors, metrics, v


def every_config(k_max, p_max, ic):
    """All runtime K, P on one instance, with edge-case widths and heights."""
    rng, frames = random.Random(1), []
    for k in [x for x in gen_core.KS if x <= k_max]:
        for p in gen_core.powers(p_max):
            for w, h in ((k + 1, k), (k + 1, 2 * p + k), (ic, k + p + 1),
                         (rng.randint(k + 1, ic), rng.randint(k, 3 * (k + p)))):
                s = rng.randint(0, 3)
                frames.append(Frame(k, p, w, h, bool(s & 1), bool(s & 2)))
    rng.shuffle(frames)
    return frames


def self_test():
    """The checker must reject damaged logs."""
    fr = [Frame(7, 4, 16, 17)]
    _, _, (ins, outs, bad) = run_core("selftest", 7, 4, 32, fr)
    def broken(edit):
        o = copy.deepcopy(outs)
        edit(o[0])
        return bool(check.check(fr, ins, o, bad, 7, 4)[0])
    t, m, data = outs[0][5]
    cases = {
        "missing beat": lambda o: o.pop(3), "extra beat": lambda o: o.append(o[-1]),
        "swapped beats": lambda o: o.insert(0, o.pop(1)),
        "mask bit cleared": lambda o: o.__setitem__(5, (t, m >> 1, data)),
        "mask bit set": lambda o: o.__setitem__(5, (t, m << 1 | 1, data)),
        "one data bit": lambda o: o.__setitem__(5, (t, m, f"{int(data, 16) ^ 1:x}")),
    }
    return [f"checker accepted: {n}" for n, e in cases.items() if not broken(e)]


def plan():
    t = {}
    for k, p in ((3, 8), (5, 8), (3, 2), (5, 4)):
        for n in (16, 32):
            t[f"original K={k} P={p} {n}x{n}"] = lambda k=k, p=p, n=n: equivalence(k, p, n)
    for k in gen_core.KS:
        for p in (1, 2, 4, 8, 16):
            h = 3 * (k + p)
            frames = [Frame(k, p, 32, h), Frame(k, p, 32, h + 1, True, True),
                      Frame(k, p, 32, h + p - 1), Frame(k, p, k + 1, h, False, True)]
            if k > 3:
                frames.append(Frame(k - 2, max(1, p // 2), 21, h, True, False))
            t[f"matrix K={k} P={p}"] = lambda k=k, p=p, fs=frames: run_core(f"m_{k}_{p}", k, p, 32, fs)
    for k, p in ((9, 8), (9, 16), (7, 4), (5, 2)):
        t[f"reconfigure K_MAX={k} P_MAX={p}"] = (
            lambda k=k, p=p: run_core(f"r_{k}_{p}", k, p, 32, every_config(k, p, 32)))
    for k, p in [(k, p) for k in gen_core.KS for p in (2, 4, 8, 16)] + [(9, 1)]:
        t[f"fixed K={k} P={p}"] = lambda k=k, p=p: run_core(
            f"f_{k}_{p}", k, p, 32, [Frame(k, p, 32, 3 * (k + p)),
                                     Frame(k, p, 32, 2 * (k + p) + 1, True, True)], True)
    t["fixed full depth K=3 P=4 W=1024"] = lambda: run_core(
        "f_depth", 3, 4, 1024, [Frame(3, 4, 1024, 8)], True)
    t["full depth K=3 P=4 W=1024"] = lambda: run_core("depth", 3, 4, 1024, [Frame(3, 4, 1024, 8)])
    t["checker self-test"] = lambda: (self_test(), [], None)
    return t


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("-j", type=int, default=min(8, os.cpu_count() or 1))
    ap.add_argument("--only", default="")
    ap.add_argument("--report", type=Path)
    a = ap.parse_args()
    tests = {n: fn for n, fn in plan().items() if a.only in n}

    def one(item):
        name, fn = item
        try:
            errors, metrics, extra = fn()
        except Exception as e:                       # a crash is a failure
            errors, metrics, extra = [f"{type(e).__name__}: {e}"], [], None
        print(("FAIL " if errors else "PASS ") + name, *errors[:4], sep="\n  " if errors else "",
              flush=True)
        return name, errors, metrics, extra

    with ThreadPoolExecutor(a.j) as ex:
        res = list(ex.map(one, tests.items()))
    failed = [r[0] for r in res if r[1]]
    print(f"{len(res) - len(failed)}/{len(res)} passed")

    if a.report:
        cols = ("T_total", "T_active", "T_warmup", "T_refill", "T_other", "II_min", "II_max", "refill_first")
        out = ["| Case | Core | " + " | ".join(cols) + " |", "|---|---|" + "---:|" * len(cols)]
        for name, errors, metrics, v in res:
            if name.startswith("original") and metrics:
                out.append(f"| {name[9:]} | original | " + " | ".join(str(v[c]) for c in cols) + " |")
                out.append(f"| {name[9:]} | cleaned | " + " | ".join(str(metrics[0][c]) for c in cols) + " |")
        out += ["", "| Test | Frames | Result |", "|---|---:|---|"]
        out += [f"| {n} | {len(m) or ''} | {'FAIL' if e else 'PASS'} |" for n, e, m, _ in res]
        a.report.write_text("\n".join(out) + "\n")
    return 1 if failed or not res else 0


if __name__ == "__main__":
    sys.exit(main())
