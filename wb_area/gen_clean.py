#!/usr/bin/env python3
"""Generate the cleaned mkLine/mkMerge sources for one entry.

    python3 wb_area/gen_clean.py K P --width W --out DIR

Writes params.bsvh, linebuffer.bsv and merger.bsv. K, P and W are fixed in the
result. The BSV is the same for every entry; all sizes come from params.bsvh.
"""
import argparse
import shutil
import sys
from pathlib import Path

SRC = Path(__file__).resolve().parent / "src"
BPP = 8


def clog2(n):
    """Bits needed for the values 0 .. n-1."""
    return max(1, (n - 1).bit_length())


def phases(k, p):
    """(store-only sweeps, first steady sweep, windows per column in the first
    emitting sweep, element offset of lane 0 in that sweep)."""
    held, sweep, store, first, shift = 0, 0, 0, None, 0
    while True:
        lanes = held + p - k + 1
        if lanes <= 0:
            store += 1
        elif first is None:
            first, shift = lanes, k - 1 - held
        if held == k - 1:
            return store, sweep, first, shift
        held, sweep = min(held + p, k - 1), sweep + 1


def params(k, p, w):
    store, steady, first, shift = phases(k, p)
    v = [
        ("B", BPP, "element bits"),
        ("KERNL", k, "K"),
        ("REPL", p, "P, windows per beat"),
        ("IMG", w, "image width"),
        ("REPLPADD", p + k - 1, "elements in the joined vector"),
        ("OVL", k - 1, "elements in an overlap word"),
        ("WIN", k * k, "elements in a window"),
        ("WINREST", k * k - k, "elements kept when a column is shifted in"),
        ("MEMIN", p * BPP, "bits of an input strip"),
        ("MEMOUT", (p + k - 1) * BPP, "bits of the joined vector"),
        ("OutBits", k * k * BPP, "bits of a window"),
        ("COLBITS", clog2(w), "column counter"),
        ("SWEEPBITS", clog2(steady + 1), "sweep counter"),
        ("STORE_SWEEPS", store, "sweeps that only store rows"),
        ("STEADY_SWEEP", steady, "first sweep with K-1 rows held"),
        ("FIRST_LANES", first, "windows per column in the first sweep that emits"),
        ("FIRST_SHIFT", shift, "element offset of lane 0 in that sweep"),
        ("SHIFT", 10, "width of the unused shift arguments of configure"),
    ]
    out = [f"// K={k} P={p} W={w}. Written by wb_area/gen_clean.py. Do not edit."]
    out += [f"#define {n} {x}" for n, x, _ in v]
    out += ["// Cycles between strips in the CPU wrapper. The buffer needs none.",
            "#ifndef LPACE", "#define LPACE 0", "#endif"]
    return "\n".join(out) + "\n"


def generate(out, k, p, w):
    if k < 2 or p < 1 or w < k + 1:
        sys.exit("need K >= 2, P >= 1 and W >= K+1")
    out.mkdir(parents=True, exist_ok=True)
    (out / "params.bsvh").write_text(params(k, p, w))
    for f in ("linebuffer.bsv", "merger.bsv"):
        shutil.copyfile(SRC / f, out / f)


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("K", type=int)
    ap.add_argument("P", type=int)
    ap.add_argument("--width", type=int, default=2048)
    ap.add_argument("--out", type=Path, required=True)
    a = ap.parse_args()
    generate(a.out, a.K, a.P, a.width)


if __name__ == "__main__":
    main()
