#!/usr/bin/env python3
"""Plant faults that depend on K, W or the switch between frames, and check that the
standalone test fails.

    python3 wb_reconf/tb/planted_faults.py

Works on copies of wb_reconf/src under wb_reconf/build.
"""
import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import run      # noqa: E402

FAULTS = {      # name: (file, text, replacement)
    "K = 7 aligned as K = 5": ("linebuffer.bsv", "unused[3:1]", "(k_now == 7 ? 2 : unused[3:1])"),
    "first sweep aligned as a later one": ("linebuffer.bsv", "first ? 4 :", "False ? 4 :"),
    "first sweep not restarted for a new frame": ("linebuffer.bsv", "first        <= True;", ""),
    "sweep one column short when W = 2048":
        ("linebuffer.bsv", "(cx == w_last)", "(cx == (w_last == 2047 ? 2046 : w_last))"),
    "beats start one column early for K = 9":
        ("merger.bsv", "(k_now - 1)", "(k_now == 9 ? 7 : k_now - 1)"),
    "last lane reads one grid row too high":
        ("merger.bsv", "grid[x][i + y]", "grid[x][i == 15 ? i + y - 1 : i + y]"),
    "mkMerge column counter not cleared": ("merger.bsv", "cx            <= 0;", ""),
    "mkLine column counter not cleared": ("linebuffer.bsv", "cx           <= 0;", ""),
}


def main():
    bad = 0
    for name, (file, old, new) in {"no fault": (None, "", ""), **FAULTS}.items():
        src = run.fresh(run.WORK / "faults" / "src")
        for f in (run.HERE / "src").iterdir():
            text = f.read_text()
            if f.name == file:
                assert text.count(old) == 1, name
                text = text.replace(old, new)
            (src / f.name).write_text(text)
        errors, _ = run.bench(src, run.WORK / "faults" / "work", False)
        ok = bool(errors) == (file is not None)
        bad += not ok
        print("OK " if ok else "BAD", name + ":", errors[0] if errors else "passes", flush=True)
    shutil.rmtree(run.WORK / "faults", ignore_errors=True)
    print("FAIL" if bad else "PASS: every planted fault is caught, and the real design passes")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
