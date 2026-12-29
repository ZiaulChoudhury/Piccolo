"""Reference model and log checker for tb/TbCore.bsv.

The expected beats, lanes and masks are derived from image geometry only: in
band b the rows 0 .. min((b+1)*P, H)-1 have arrived, so the windows that become
complete in that band are those whose bottom row lies in the band.
"""
from collections import namedtuple

Frame = namedtuple("Frame", "k p w h stall_in stall_out", defaults=(False, False))


def pix(r, c):
    r &= 0xFFFF
    a = (r << 4) + (r << 1) + r + (r >> 3)
    b = (c << 3) + (c << 1) + c + (c >> 5)
    return (a ^ (b + (r << 2))) & 0xFF


def expected(fr, f):
    """[(band, [window bytes of each valid lane])], one entry per output beat."""
    k, p, w, h = fr[:4]
    img = [bytes(pix(r + 37 * f, c) for r in range(h)) for c in range(w)]   # by column
    beats, total = [], 0
    for b in range(-(-h // p)):
        first = max(0, b * p - k + 1)
        last = min((b + 1) * p, h) - k
        if last < first:
            continue
        for c in range(k - 1, w):
            beats.append((b, [b"".join(img[c - j][t:t + k] for j in range(k))
                              for t in range(first, last + 1)]))
            total += last - first + 1
    assert total == (w - k + 1) * (h - k + 1)
    return beats


def parse(path):
    ins, outs, bad, ended = {}, {}, [], False
    for line in open(path):
        t = line.split()
        if t[0] == "I":
            ins.setdefault(int(t[1]), []).append(int(t[2]))
        elif t[0] == "O":
            outs.setdefault(int(t[1]), []).append((int(t[2]), int(t[3], 16), t[4]))
        elif t[0] == "X":
            bad.append(f"frame {t[1]}: output changed while stalled at cycle {t[2]}")
        elif t[0] == "E":
            ended = True
    if not ended:
        bad.append("simulation did not finish")
    return ins, outs, bad


def check(frames, ins, outs, bad, k_max, p_max):
    """Return (errors, per-frame metrics)."""
    errors, metrics = list(bad), []
    lane_bytes = k_max * k_max
    if set(outs) - set(range(len(frames))):
        errors.append("beats outside the listed frames")
    for f, fr in enumerate(frames):
        exp, got = expected(fr, f), outs.get(f, [])
        tag = f"frame {f} K={fr.k} P={fr.p} {fr.w}x{fr.h}"
        if len(ins.get(f, [])) != fr.w * -(-fr.h // fr.p):
            errors.append(f"{tag}: accepted {len(ins.get(f, []))} strips")
        if len(got) != len(exp):
            errors.append(f"{tag}: {len(got)} beats, expected {len(exp)}")
        for n, ((_, wins), (_, mask, data)) in enumerate(zip(exp, got)):
            if mask != (1 << len(wins)) - 1:
                errors.append(f"{tag}: beat {n} mask {mask:x}, expected {len(wins)} lanes")
            raw = int(data, 16).to_bytes(lane_bytes * p_max, "little")
            for j, want in enumerate(wins):
                if raw[j * lane_bytes:j * lane_bytes + fr.k ** 2] != want:
                    errors.append(f"{tag}: beat {n} lane {j} data")
        if got and len(got) == len(exp):
            metrics.append(timing([b for b, _ in exp], ins[f], [g[0] for g in got]))
    return errors, metrics


def timing(bands, t_in, t_out):
    """Definitions of window_poc/tb_line_merge_ii: II only inside a band."""
    gaps = [(b - a, x == y) for a, b, x, y in zip(t_out, t_out[1:], bands, bands[1:])]
    ii = [g for g, same in gaps if same]
    refill = [g - 1 for g, same in gaps if not same]
    return dict(T_total=t_out[-1] - t_in[0] + 1, T_active=len(t_out),
                T_warmup=t_out[0] - t_in[0], T_refill=sum(refill),
                T_other=sum(g - 1 for g in ii), II_min=min(ii, default=1),
                II_max=max(ii, default=1), refill_first=refill[0] if refill else 0,
                refill_max=max(refill, default=0))
