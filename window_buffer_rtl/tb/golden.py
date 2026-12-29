#!/usr/bin/env python3
"""Golden model for the cleaned window-buffer core.

Checks every byte of every output window against the reference.
Requires ALL (W-K+1)*(H-K+1) windows — no fill waste.
Checks the lane valid mask on every beat.

Usage:
    python3.11 golden.py <dump.txt> W H K P [--pmax PMAX] [--winbits WINBITS]
"""
import sys


def pix(r, c):
    a = (r << 4) + (r << 1) + r + (r >> 3)
    b = (c << 3) + (c << 1) + c + (c >> 5)
    return (a ^ (b + (r << 2))) & 0xFF


def check_dump(path, w, h, k, p, pmax, winbits):
    """Compare every window and mask against reference.
    Returns (checked, mismatches, mask_errors)."""
    img = [bytes(pix(r, c) for c in range(w)) for r in range(h)]
    cols = [bytes(img[r][c] for r in range(h)) for c in range(w)]
    n = k * k
    ncol = w - k + 1
    nrow = h - k + 1
    # Reference windows: ref[c][r] = bytes for window at (r, c)
    ref = {}
    for c in range(ncol):
        ref[c] = []
        for r in range(nrow):
            win = b""
            for j in range(k):
                col_idx = c + k - 1 - j
                win += cols[col_idx][r:r + k]
            ref[c].append(win)

    fill_sweeps = 0 if p >= k else -(-( k - 1) // p)
    fill_waste = fill_sweeps * p - (k - 1) if p < k else 0
    nbands = -(-h // p)
    beat_bytes = pmax * (winbits // 8)

    lines = open(path).read().strip().split("\n")

    mism = 0
    mask_err = 0
    checked = 0
    row = 0

    # The last fill sweep may also emit if fill_waste > 0
    first_output_band = fill_sweeps
    if fill_waste > 0 and fill_sweeps > 0:
        first_output_band = fill_sweeps - 1  # last fill sweep emits too

    for b in range(nbands):
        if b < first_output_band:
            continue

        # Compute expected valid lanes for this band
        if b == first_output_band and p >= k:
            lanes = p - k + 1
        elif b == first_output_band and fill_waste > 0:
            lanes = p - fill_waste  # last fill sweep: reduced lanes
        elif b == fill_sweeps and p < k and fill_waste == 0:
            lanes = p
        else:
            lanes = p
        # Clip to remaining output rows
        lanes = min(lanes, nrow - row)
        if lanes <= 0:
            break

        for c in range(ncol):
            beat_idx = (b - first_output_band) * ncol + c
            if beat_idx >= len(lines):
                mism += 1
                continue

            # Parse dump line: "<beat_hex> <vmask_hex> <nvalid_hex>"
            parts = lines[beat_idx].split()
            if len(parts) < 1:
                mism += 1
                continue
            data = int(parts[0], 16).to_bytes(beat_bytes, "little")
            vmask = int(parts[1], 16) if len(parts) > 1 else 0
            nvalid = int(parts[2], 16) if len(parts) > 2 else p

            # Check mask
            for j in range(pmax):
                bit_set = (vmask >> j) & 1
                # Lane j should be valid if j < lanes AND row+j < nrow
                expected_valid = 1 if (j < lanes and row + j < nrow) else 0
                if bit_set != expected_valid:
                    mask_err += 1
                    if mask_err <= 3:
                        print("MASK_ERR beat=%d lane=%d got=%d expected=%d row=%d" %
                              (beat_idx, j, bit_set, expected_valid, row + j))

            # Check window data for valid lanes
            for j in range(lanes):
                if row + j >= nrow:
                    break
                win_start = j * (winbits // 8)
                win_end = win_start + n
                got = data[win_start:win_end]
                expected = ref[c][row + j]
                checked += 1
                if got != expected:
                    mism += 1
                    if mism <= 5:
                        print("MISMATCH beat=%d lane=%d col=%d row=%d" %
                              (beat_idx, j, c, row + j))
                        print("  got:      %s" % got.hex())
                        print("  expected: %s" % expected.hex())
        row += lanes

    if row != nrow:
        print("ROW COUNT MISMATCH: got %d expected %d" % (row, nrow))
        mism += 1

    # Check total beat count
    expected_beats = (nbands - first_output_band) * ncol
    if len(lines) != expected_beats:
        print("BEAT COUNT: got %d expected %d" % (len(lines), expected_beats))
        # Extra beats are an error
        if len(lines) > expected_beats:
            mism += len(lines) - expected_beats

    return checked, mism, mask_err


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
            pmax = int(sys.argv[i + 1]); i += 2
        elif sys.argv[i] == "--winbits":
            winbits = int(sys.argv[i + 1]); i += 2
        else:
            i += 1

    checked, mism, mask_err = check_dump(path, w, h, k, p, pmax, winbits)
    if mism == 0 and mask_err == 0:
        print("PASS checked=%d windows, mask_ok" % checked)
    else:
        print("FAIL checked=%d mismatches=%d mask_errors=%d" % (checked, mism, mask_err))
    sys.exit(0 if (mism == 0 and mask_err == 0) else 1)


if __name__ == "__main__":
    main()
