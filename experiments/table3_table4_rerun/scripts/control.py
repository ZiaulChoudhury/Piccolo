"""Same ELF files on unfixed and fixed RTL: the effect of the fix alone."""
import csv, re
from pathlib import Path
W = Path(__file__).resolve().parent; L = W / "results/logs"
S = {(int(r["img"]), int(r["p"])): r for r in csv.DictReader(open(W / "results/table3_summary.csv"))}
def rd(d, i, p):
    t = lambda m: (L / d / f"run_{i}p{p}_{m}.log").read_text(errors="replace")
    g = lambda m, k: [int(x) for x in re.findall(rf"^C4_F\d: .*?\b{k}=(\d+)", t(m), re.M)]
    P, D, FU = g("C4_PINGPONG", "P"), g("C4_PINGPONG", "drain"), g("C4_INSTR", "FU"); assert len(P) == len(D) == len(FU) == 4
    F = [f + x / p for f, x in zip(FU, D)]
    r = re.search(r"ROOF: mode=C2_dstart .*cycles=(\d+) golden=PASS mkLine=(\d+)/\d+ mkMerge=(\d+)/", t("C2_DSTART"))
    assert "G5=PASS" in t("C4_INSTR")
    return dict(P=P, D=D, FU=FU, T4=P[0] + sum(max(F[n], P[n + 1]) for n in range(3)) + F[3], C2=int(r[1]), busy=(int(r[2]), int(r[3])))
def rows():
    out = []
    for (i, p), s in S.items():
        a, b = rd("control_unfixed", i, p), rd("table3", i, p); c = int(s["c_sw"])
        assert float(s["t4_unrounded"]) == b["T4"]
        out.append(dict(img=i, p=p, paper=float(s["old_t4_unrounded"]), unfixed=a["T4"], fixed=b["T4"], s4_unfixed=f"{4*c/a['T4']:.2f}", s4_fixed=f"{4*c/b['T4']:.2f}", FUu=a["FU"], FUf=b["FU"], same=a["P"] == b["P"] and a["D"] == b["D"], c2=(a["C2"], b["C2"]), busy=(a["busy"], b["busy"])))
    return out
if __name__ == "__main__":
    for r in rows(): print(r)
