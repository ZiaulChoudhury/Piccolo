#!/usr/bin/env python3
"""Compare vector-consumer dumps against the software pixel reference."""
from __future__ import annotations

import argparse
import pathlib
import sys


def expected_windows(img: int, k: int, p: int) -> list[bytes]:
    image = [[((r + 1) * (c + 1)) % 100 for c in range(img)] for r in range(img)]
    nrows = img - k + 1
    ncols = img - k + 1
    repl1 = p - k + 1
    repl2 = p
    out: list[bytes] = []
    steady = False
    i = 0
    j = 0
    r = 0
    nwin = nrows * ncols
    for _ in range(nwin):
        row0 = (i + r) if steady else r
        col0 = j
        pix = bytearray()
        for c in range(k - 1, -1, -1):
            for rr in range(k):
                pix.append(image[row0 + rr][col0 + c])
        out.append(bytes(pix))
        r += 1
        if r == (repl2 if steady else repl1):
            r = 0
            j += 1
            if j == ncols:
                j = 0
                if not steady:
                    steady = True
                    i = repl1
                else:
                    i += repl2
    return out


def win_sum(pix: bytes) -> int:
    return sum(pix)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--img", type=int, required=True)
    ap.add_argument("--k", type=int, default=3)
    ap.add_argument("--p", type=int, required=True)
    ap.add_argument("--frames", type=int, default=1)
    ap.add_argument("--windows", type=pathlib.Path, default=pathlib.Path("vec_windows.bin"))
    ap.add_argument("--sums", type=pathlib.Path, default=pathlib.Path("vec_sums.bin"))
    args = ap.parse_args()

    exp_one = expected_windows(args.img, args.k, args.p)
    nwin = len(exp_one)
    exp = exp_one * args.frames
    win_bytes = args.k * args.k

    data = args.windows.read_bytes()
    if len(data) != nwin * args.frames * win_bytes:
        print(
            f"VEC_DUMP FAIL size windows={len(data)} "
            f"exp={nwin * args.frames * win_bytes} nwin={nwin} frames={args.frames}"
        )
        return 1

    fails = 0
    for i, e in enumerate(exp):
        got = data[i * win_bytes : (i + 1) * win_bytes]
        if got != e:
            if fails < 8:
                print(f"VEC_DUMP pixel FAIL i={i} got={list(got)} exp={list(e)}")
            fails += 1

    if args.sums.exists():
        sdata = args.sums.read_bytes()
        if len(sdata) != nwin * args.frames * 4:
            print(f"VEC_DUMP FAIL size sums={len(sdata)} exp={nwin * args.frames * 4}")
            return 1
        for i, e in enumerate(exp):
            got_s = int.from_bytes(sdata[i * 4 : (i + 1) * 4], "little")
            exp_s = win_sum(e)
            if got_s != exp_s:
                if fails < 8:
                    print(f"VEC_DUMP sum FAIL i={i} got={got_s} exp={exp_s}")
                fails += 1

    if fails:
        print(f"VEC_DUMP GOLDEN FAIL fails={fails} nwin={nwin} frames={args.frames}")
        return 1
    print(f"VEC_DUMP GOLDEN PASS {nwin}/{nwin} windows frames={args.frames} (pixels+sums)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
