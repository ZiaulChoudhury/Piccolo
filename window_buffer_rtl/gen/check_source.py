#!/usr/bin/env python3
"""Check the mkHardware stimulus and the signature mapping.

Mirrors fn_ca_rule, fn_ca_seed and fn_ruler in src/Hardware.bsv. Fails if any
input bit is constant, if two bits are equal, inverse, or a short delay of one
another, or if the copies of one pixel can cancel in the signature.
"""
import sys


def check_width(width, cycles=2048, delays=32):
    cells = width + 64
    rule = sum(1 << i for i in range(cells) if (i * i + i // 3) % 7 < 3)
    s = sum(1 << i for i in range(cells) if (i * 5 + (i // 7) * 3 + 1) % 11 < 5)
    mask, states = (1 << cells) - 1, []
    for _ in range(cycles + delays):
        states.append(s)
        s = ((s << 1) ^ (s >> 1) ^ (s & rule)) & mask
    streams = []
    for i in range(32, 32 + width):
        v = 0
        for t, x in enumerate(states):
            v |= (x >> i & 1) << t
        streams.append(v)
    full = (1 << cycles) - 1
    seen = {}
    for i, v in enumerate(streams):
        base = v & full
        ones = bin(base).count("1")
        if not 0.4 < ones / cycles < 0.6:
            return f"width {width}: bit {i} is 1 in {ones} of {cycles} cycles"
        for x in (base, base ^ full):
            if x in seen:
                return f"width {width}: bits {i} and {seen[x]} are equal or inverse"
            seen[x] = i
    for i, v in enumerate(streams):
        for dly in range(1, delays):
            if seen.get(v >> dly & full, i) != i:
                return f"width {width}: bit {i} delayed by {dly} repeats another bit"
    return None


def check_ruler(k_max=9):
    ruler = [0 if m % 2 == 0 else 1 if m % 4 == 1 else 2 if m % 8 == 3 else 3 for m in range(16)]
    for start in range(16):
        parity = 0
        for n in range(1, k_max + 1):
            parity ^= 1 << ruler[(start + n - 1) % 16]
            if parity == 0:
                return f"{n} lanes from {start} cancel"
    return None


if __name__ == "__main__":
    bad = [e for e in [check_ruler()] + [check_width(8 * p) for p in
           (1, 2, 4, 8, 16, 32, 64, 128, 256, 512)] if e]
    print("\n".join(bad) if bad else "PASS stimulus and signature mapping")
    sys.exit(1 if bad else 0)
