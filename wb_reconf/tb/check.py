"""Frames of the standalone test and the check of its log. Used by run.py.

The expected windows come from image geometry, K and W only: after sweep s the rows
0 .. (s+1)*P-1 have arrived, and the windows a sweep completes are those whose bottom
row lies in it. In a lane, element x*9+y is column x from the newest and row y from the
top. Only x < K and y < K are compared; the other elements are undefined.
"""

P, KMAX = 16, 9

# (K, W, sweeps, columns of a last, incomplete sweep). K goes up and down, and so does W.
# A frame that stops inside a sweep leaves the column counters and the overlap memory in
# the middle of a row for the next frame.
FRAMES = [(k, w or k + 1, 2 if w == 2048 else 3, 0)
          for ks, w in (((3, 5, 7, 9), 16), ((9, 7, 5, 3), 100), ((3, 9, 5, 7), 2048),
                        ((9, 3, 7, 5), 33), ((5, 9, 3, 7), None))
          for k in ks] + [(3, 16, 3, 5), (9, 2047, 2, 1000), (9, 16, 1, 11), (5, 40, 2, 2), (7, 20, 2, 0)]
assert all(k < w <= 2048 and x < w for k, w, _, x in FRAMES)


def pix(f, r, c):
    r += 37 * f
    a = (r << 4) + (r << 1) + r + (r >> 3)
    b = (c << 3) + (c << 1) + c + (c >> 5)
    return (a ^ (b + (r << 2))) & 0xFF


def config(stall):
    """tb_config.bsvh"""
    def table(i):
        return "{" + ", ".join(str(f[i]) for f in FRAMES) + "}"
    return (f"#define TB_FRAMES {len(FRAMES)}\n#define TB_K {table(0)}\n#define TB_W {table(1)}\n"
            f"#define TB_S {table(2)}\n#define TB_X {table(3)}\n#define TB_STALL {int(stall)}\n")


def expected(k, w, sweeps, extra):
    """[(sweep, column, image row of lane 0, windows)] for every beat, in order."""
    beats = []
    for s in range(sweeps):
        first, last = max(0, s * P - k + 1), (s + 1) * P - k
        beats += [(s, c, first, last - first + 1) for c in range(k - 1, w)]
    # Every window of the image exactly once.
    seen = {(top + j, c - k + 1) for _, c, top, n in beats for j in range(n)}
    assert len(seen) == sum(b[3] for b in beats) == (w - k + 1) * (sweeps * P - k + 1)
    return beats + [(sweeps, c, sweeps * P - k + 1, P) for c in range(k - 1, extra)]


def check(log, stall):
    """Return (errors, one summary line per frame)."""
    ins, outs, ended = {}, {}, False
    for line in open(log):
        t = line.split()
        if t[0] == "I":
            ins.setdefault(int(t[1]), []).append(int(t[2]))
        elif t[0] == "O":
            outs.setdefault(int(t[1]), []).append((int(t[2]), t[3:]))
        else:
            ended = True
    errors, lines = [] if ended else ["simulation did not finish"], []
    for f, (k, w, sweeps, extra) in enumerate(FRAMES):
        tag, got, exp, bad = f"frame {f} K={k} W={w}", outs.get(f, []), expected(k, w, sweeps, extra), 0
        if len(ins.get(f, [])) != w * sweeps + extra:
            errors.append(f"{tag}: {len(ins.get(f, []))} strips accepted, sent {w * sweeps + extra}")
        if len(got) != len(exp):
            errors.append(f"{tag}: {len(got)} beats, expected {len(exp)}")
            continue
        cols = [bytes(pix(f, r, c) for r in range((sweeps + 1) * P)) for c in range(w)]
        for (s, c, top, lanes), (_, data) in zip(exp, got):
            for j in range(lanes):
                raw = bytes.fromhex(data[j])[::-1]
                if any(raw[x * KMAX:x * KMAX + k] != cols[c - x][top + j:top + j + k]
                       for x in range(k)):
                    bad += 1
                    if bad < 3:
                        errors.append(f"{tag} sweep {s} column {c} lane {j}: wrong window")
        ii = max([b[0] - a[0] for a, b, x, y in zip(got, got[1:], exp, exp[1:]) if x[0] == y[0]])
        gap = max([b[0] - a[0] - 1 for a, b, x, y in zip(got, got[1:], exp, exp[1:])
                   if x[0] != y[0]], default=k - 1)
        if not stall and ii != 1:
            errors.append(f"{tag}: {ii} cycles between beats inside a band")
        if not stall and gap != k - 1:
            errors.append(f"{tag}: {gap} idle cycles between bands, expected {k - 1}")
        lines.append(f"  frame {f:2}: K={k} W={w:4} sweeps={sweeps}{f'+{extra} columns' if extra else ''} beats={len(got):4} "
                     f"windows compared={sum(b[3] for b in exp):5} wrong={bad}"
                     + ("" if stall else f" cycles per beat={ii} idle between bands={gap}"))
    return errors, lines
