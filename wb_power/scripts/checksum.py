#!/usr/bin/env python3
"""Expected checksum of power_sobel.c. usage: checksum.py <W> <H>"""
import sys
W, H = int(sys.argv[1]), int(sys.argv[2])
px = lambda r, c: ((r + 1) * (c + 1)) % 100
s = 0
for r in range(H - 2):
    for c in range(W - 2):
        p = [[px(r + y, c + x) for x in range(3)] for y in range(3)]
        gx = -p[0][0] + p[0][2] - 2 * p[1][0] + 2 * p[1][2] - p[2][0] + p[2][2]
        gy = -p[0][0] - 2 * p[0][1] - p[0][2] + p[2][0] + 2 * p[2][1] + p[2][2]
        s = (s * 31 + min(255, abs(gx) + abs(gy))) & 0xFFFFFFFF
print(s)
