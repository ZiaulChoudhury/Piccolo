## Findings

**Flip-flops.** `mkMerge` has exactly `K*(P+K-1)*D` window flip-flops at every finished
point. Its only other registers are the lane count and the valid bit. `mkLine` adds the
strip register, `P*D`, and small counters. In the `3_256` netlist the one extra register
is `lanes_reg[5]_rep`, a copy of one lane-count bit that Vivado made for fan-out. Other
points with one extra flip-flop show the same count and were not opened.

**LUTs do not depend on K once P >= K.** The realignment is then a two-way choice between
the first sweep and later ones for `P*D` bits, whatever K is. The rest is control and the
lane mask.

**LUTs are lowest when P < K and P divides K-1** (`3_2`, `5_2`, `5_4`, `7_2`, `9_2`, `9_4`,
`9_8`). Every sweep that emits has the full overlap, so the realignment is wiring and only
about 25 LUTs of control remain.

**K = 7: 72 LUTs at P = 4, 59 at P = 8.** `7_4` is the only point where the fill ends inside
a strip, so its realignment chooses between 4 and 6 stored rows. That takes two bits of
the row counter, and each multiplexer is a LUT4. At P = 8 the choice is between 0 and 6
rows, one bit decides, and the multiplexers are LUT3. Both have 64 of them, but two LUT3
with a common select fit in one physical LUT and two LUT4 often do not.

**K = 9: 25 LUTs at P = 2, 23 at P = 4.** Neither has realignment multiplexers. The
difference is in the control logic of `mkLine`.

**BRAM does not depend on P.** The memory is `(K-1)*D` by 1024 in every configuration.

## Code changes

None in `src/` or `gen/`, so no earlier result is affected. The changes are the build
target, the tests and `synth/run_synth.py`. One of them fixes a reporting bug: a build
that failed the inventory check could be counted as built by `make all-verilog`. All
earlier builds had printed PASS.

## Interruptions

All jobs were killed together at 19:19 by something outside the flow, with no Vivado
error and no out-of-memory message. The three points in progress were restarted from the
beginning. Finished points were not rerun.
