#!/usr/bin/env python3
"""Golden model for the cleaned window-buffer core.

Reuses the same pixel function and window layout as tb_line_merge_suite.py.
Checks every byte of every output window against the reference.

Usage:
    python3.11 golden.py <dump.txt> W H K P [--pmax PMAX] [--winbits WINBITS]
"""
import sys


def pix(r, c):
    a = (r << 4) + (r << 1) + r + (r >> 3)
    b = (c << 3) + (c << 1) + c + (c >> 5)
    return (a ^ (b + (r << 2))) & 0xFF


def check_dump(path, w, h, k, p, pmax, winbits):
    """Compare every window with the reference. Returns (checked, mismatches)."""
    img = [bytes(pix(r, c) for c in range(w)) for r in range(h)]
    cols = [bytes(img[r][c] for r in range(h)) for c in range(w)]
    # Reference: for each output column c, for each row r, the window is
    # K elements from K columns (rightmost to leftmost), each top to bottom.
    # Lowest bytes = rightmost column.
    n = k * k
    ncol = w - k + 1
    ref = {}
    for c in range(ncol):
        ref[c] = []
        for r in range(h - k + 1):
            win = b""
            for j in range(k):  # j=0: rightmost column (c+k-1), j=k-1: leftmost (c)
                col_idx = c + k - 1 - j
                win += cols[col_idx][r:r+k]
            ref[c].append(win)

    # Count bands and expected beats
    fill_sweeps = 0 if p >= k else -(-( k - 1) // p)
    fill_waste = fill_sweeps * p - (k - 1) if p < k else 0
    nbands = -(-h // p)
    lines = open(path).read().split()
    beat_bytes = pmax * (winbits // 8)

    mism = 0
    checked = 0
    row = fill_waste  # skip wasted rows from fill

    for b in range(nbands):
        if b < fill_sweeps:
            continue  # fill sweeps produce no output
        if b == fill_sweeps and p >= k:
            lanes = p - k + 1  # first band has fewer lanes
        else:
            lanes = p  # all P lanes valid after fill
        lanes = min(lanes, h - k + 1 - row)
        for c in range(ncol):
            beat_idx = (b - fill_sweeps) * ncol + c
            if beat_idx >= len(lines):
                mism += 1
                continue
            data = int(lines[beat_idx], 16).to_bytes(beat_bytes, "little")
            for j in range(lanes):
                win_start = j * (winbits // 8)
                win_end = win_start + n
                got = data[win_start:win_end]
                expected = ref[c][row + j]
                checked += 1
                if got != expected:
                    mism += 1
                    if mism <= 5:
                        print("MISMATCH beat=%d lane=%d col=%d row=%d" % (beat_idx, j, c, row+j))
                        print("  got:      %s" % got.hex())
                        print("  expected: %s" % expected.hex())
        row += lanes

    if row != h - k + 1:
        print("ROW COUNT MISMATCH: got %d expected %d" % (row, h - k + 1))
        mism += 1

    return checked, mism


def main():
    if len(sys.argv) < 6:
        print("Usage: golden.py <dump.txt> W H K P [--pmax PMAX] [--winbits WINBITS]")
        sys.exit(1)

    path = sys.argv[1]
    w, h, k, p = int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5])

    pmax = p
    winbits = k * k * 8
    i = 6
    while i < len(sys.argv):
        if sys.argv[i] == "--pmax":
            pmax = int(sys.argv[i+1]); i += 2
        elif sys.argv[i] == "--winbits":
            winbits = int(sys.argv[i+1]); i += 2
        else:
            i += 1

    checked, mism = check_dump(path, w, h, k, p, pmax, winbits)
    if mism == 0:
        print("PASS checked=%d windows" % checked)
    else:
        print("FAIL checked=%d mismatches=%d" % (checked, mism))
    sys.exit(0 if mism == 0 else 1)


if __name__ == "__main__":
    main()
