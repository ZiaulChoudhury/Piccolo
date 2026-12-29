#!/usr/bin/env python3
"""Generate the BSV for one window-buffer configuration.

    python3.11 gen/gen_core.py K P [--ic IC] [--d D] [--fixed] --out DIR

K, P, IC and D are the maxima (K_MAX, P_MAX, IC_MAX, D). The sources in src/
are the same for every configuration; this script copies them and writes
params.bsvh with every derived width. In configurable mode the core accepts any
K in {3,5,7,9} up to K_MAX, any power of two P up to P_MAX and any I_c from K+1
up to IC_MAX at run time. With --fixed they are constants equal to the maxima.
"""
import argparse
import shutil
import sys
from pathlib import Path

SRC = Path(__file__).resolve().parent.parent / "src"
SOURCES = ("linebuffer.bsv", "merger.bsv", "Core.bsv", "Hardware.bsv")
KS = (3, 5, 7, 9)


def clog2(n):
    """Bits needed for the values 0 .. n-1."""
    return max(1, (n - 1).bit_length())


def powers(p_max):
    return [1 << i for i in range(p_max.bit_length())]


def emitting_stored(k, p):
    """Values of `stored` (rows already held) in sweeps that emit windows."""
    out, stored = set(), 0
    while True:
        if stored + p > k - 1:
            out.add(stored)
        if stored == k - 1:
            return out
        stored = min(stored + p, k - 1)


def derive(k, p, ic, d, fixed):
    pairs = [(k, p)] if fixed else [(a, b) for a in KS if a <= k for b in powers(p)]
    align = set().union(*(emitting_stored(a, b) for a, b in pairs))
    p_bits, s_bits = clog2(p + 1), clog2(k)
    xor1 = -(-k * k * d // 36)
    return dict(
        D_BITS=d, K_MAX=k, P_MAX=p, IC_MAX=ic, FIXED_MODE=int(fixed),
        OVL_ELEMS=k - 1, AGG_ELEMS=p + k - 1, WIN_ELEMS=k * k, WIN_BITS=k * k * d,
        COL_BITS=clog2(ic), IC_BITS=clog2(ic + 1), P_BITS=p_bits, K_BITS=clog2(k + 1),
        S_BITS=s_bits, CALC_BITS=max(p_bits, s_bits) + 2,
        ALIGN_MASK=sum(1 << s for s in align),
        CA_BITS=p * d + 64, XOR1=xor1, XOR1_BITS=xor1 * 36,
        XOR3=max(1, -(-((p + 1) // 2) // 36)),
    )


def generate(out, k, p, ic, d, fixed):
    out.mkdir(parents=True, exist_ok=True)
    for f in SOURCES:
        shutil.copyfile(SRC / f, out / f)
    lines = ["// Written by gen/gen_core.py. Do not edit."]
    lines += [f"#define {n} {v}" for n, v in derive(k, p, ic, d, fixed).items()]
    (out / "params.bsvh").write_text("\n".join(lines) + "\n")


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("K", type=int)
    ap.add_argument("P", type=int)
    ap.add_argument("--ic", type=int, default=1024)
    ap.add_argument("--d", type=int, default=8)
    ap.add_argument("--fixed", action="store_true")
    ap.add_argument("--out", type=Path, required=True)
    a = ap.parse_args()
    if a.K not in KS:
        sys.exit(f"K must be one of {KS}")
    if not 1 <= a.P <= 512 or a.P & (a.P - 1):
        sys.exit("P must be a power of two from 1 to 512")
    if a.ic < a.K + 1:
        sys.exit("IC must be at least K+1")
    generate(a.out, a.K, a.P, a.ic, a.d, a.fixed)


if __name__ == "__main__":
    main()
