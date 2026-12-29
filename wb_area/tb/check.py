"""Standalone validation of mkLine + mkMerge, used by flow.py.

flow.py simulates the Verilog that will be synthesized, under mkTbLineMerge.
This checks the log against windows computed from image geometry only: after
sweep s the rows 0 .. (s+1)*P-1 have arrived, and the windows a sweep completes
are those whose bottom row lies in it.

Adapted from window_poc/tb_line_merge_suite.py. The reference model now covers
K = 7, P = 4, where one sweep both ends the fill and emits.
"""

FRAMES = 2


def pix(r, c):
    a = (r << 4) + (r << 1) + r + (r >> 3)
    b = (c << 3) + (c << 1) + c + (c >> 5)
    return (a ^ (b + (r << 2))) & 0xFF


def sweeps_needed(k, p):
    """Sweeps until two of them have emitted."""
    n = emitted = 0
    while emitted < 2:
        n += 1
        emitted += n * p >= k
    return n


def expected(k, p, w, sweeps):
    """[(sweep, column, first row, windows)] for every beat, in order."""
    beats = []
    for s in range(sweeps):
        first, last = max(0, s * p - k + 1), (s + 1) * p - k
        if last >= first:
            beats += [(s, c, first, last - first + 1) for c in range(k - 1, w)]
    # Every window exactly once.
    assert sum(b[3] for b in beats) == (w - k + 1) * (sweeps * p - k + 1)
    return beats


def config(k, p, stall):
    """tb_config.bsvh"""
    return (f"#define TB_SWEEPS {sweeps_needed(k, p)}\n#define TB_FRAMES {FRAMES}\n"
            f"#define TB_CHECK_ALL {int(p <= 16)}\n#define TB_STALL {int(stall)}\n")


def check(log, k, p, w, stall):
    """Return (errors, summary)."""
    sweeps, check_all = sweeps_needed(k, p), p <= 16
    ins, outs, ended = {}, {}, False
    for line in open(log):
        t = line.split()
        if t[0] == "I":
            ins.setdefault(int(t[1]), []).append(int(t[2]))
        elif t[0] == "O":
            outs.setdefault(int(t[1]), []).append((int(t[2]), t[3]))
        else:
            ended = True
    errors = [] if ended else ["simulation did not finish"]
    exp = expected(k, p, w, sweeps)
    compared = ii = gap = 0
    for f in range(FRAMES):
        got = outs.get(f, [])
        if len(ins.get(f, [])) != w * sweeps:
            errors.append(f"frame {f}: {len(ins.get(f, []))} strips accepted, sent {w * sweeps}")
        if len(got) != len(exp):
            errors.append(f"frame {f}: {len(got)} beats, expected {len(exp)}")
            continue
        cols = [bytes(pix(r + 37 * f, c) for r in range(sweeps * p)) for c in range(w)]
        for (s, c, top, lanes), (_, data) in zip(exp, got):
            if data == "-":
                if check_all or c < k + 3 or c >= w - 4:
                    errors.append(f"frame {f} sweep {s} column {c}: beat not logged")
                continue
            # Lowest bytes: newest column, top row first.
            raw = int(data, 16).to_bytes(k * k * p, "little")
            for j in range(lanes):
                compared += 1
                want = b"".join(cols[c - x][top + j:top + j + k] for x in range(k))
                if raw[j * k * k:(j + 1) * k * k] != want:
                    errors.append(f"frame {f} sweep {s} column {c} lane {j}: wrong window")
        for (ta, _), (tb, _), a, b in zip(got, got[1:], exp, exp[1:]):
            if a[0] == b[0]:
                ii = max(ii, tb - ta)
            else:
                gap = max(gap, tb - ta - 1)
    if not stall:
        if ii != 1:
            errors.append(f"{ii} cycles between beats inside a band")
        if gap != k - 1:
            errors.append(f"{gap} idle cycles between bands, expected {k - 1}")
    summary = (f"sweeps={sweeps} frames={FRAMES} beats={FRAMES * len(exp)} "
               f"windows={FRAMES * sum(b[3] for b in exp)} compared={compared}"
               + ("" if stall else f" cycles_per_beat={ii} idle_between_bands={gap}"))
    return errors, summary
