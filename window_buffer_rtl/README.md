# Cleaned Standalone Window-Buffer Core

A cleaned, standalone hybrid window-buffer core in Bluespec SystemVerilog (BSV), extracted from the Piccolo `window_poc/` proof-of-concept. This RTL is intended for clean area and power measurements for the ACM TACO paper.

## Quick Start

```bash
# Generate Verilog for one configuration
make verilog K=3 P=8 IC=1024 D=8

# Run simulation tests
make sim K=3 P=8 W=16 H=16

# Run the full test suite
bash tb/run_tests.sh
```

Requires: `bsc` (Bluespec compiler), Python 3.7+.

## Folder Layout

```
window_buffer_rtl/
  README.md                 # This file
  Makefile                  # Build automation
  gen/
    gen_core.py             # Generator: writes BSV for one (K,P,IC,D) config
  tb/
    TbCore.bsv              # Self-checking Bluesim testbench
    golden.py               # Python golden model for window verification
    run_tests.sh            # Full regression test runner
  reports/
    build_checks.md         # Build pass/fail table
    equivalence.md          # Comparison with original Piccolo RTL
  generated/
    3_8/                    # Committed example: K=3, P=8
    9_64/                   # Committed example: K=9, P=64
  build/                    # Not committed (simulation artifacts)
```

## Interface

### mkCore

The core module joins `mkLine` (overlap memory + aggregate formation) and `mkMerge` (column extraction + window assembly).

| Method | Type | Description |
|--------|------|-------------|
| `put(strip)` | Action | Input strip of P_MAX elements. Only low P elements carry data. |
| `put_ready` | Bool | Input backpressure |
| `get_beat` | ActionValue | Returns (P_MAX windows, valid mask). |
| `get_ready` | Bool | Output valid |
| `configure(K, P, IC)` | Action | Set runtime parameters (must call before start) |
| `start` | Action | Begin processing (call one cycle after configure) |
| `clean` | Action | Reset control state |
| `drained` | Bool | No data in flight |

### mkHardware

Synthesis wrapper with constant pin count across all configurations.

| Pin | Dir | Width | Description |
|-----|-----|-------|-------------|
| CLK | in | 1 | Clock |
| RST_N | in | 1 | Active-low reset |
| out_sig | out | 4 | XOR-reduced output signature |
| cfg_write_cfg_valid | in | 1 | Configuration write strobe |
| cfg_write_cfg_sel | in | 2 | 0=K, 1=P, 2=IC, 3=start |
| cfg_write_cfg_data | in | 16 | Configuration value |

Protocol: after reset, write K, P, IC on separate cycles (sel=0,1,2), then write sel=3 to start.

## Storage Comparison

### K=3, P=8, IC=1024

| Structure | Original | Cleaned | Notes |
|-----------|---------|---------|-------|
| Overlap BRAM | 4096×32 (generated as 8192×32 = 262,144 bits) | 1024×16 = 16,384 bits | Exactly sized: (K-1)*D × IC |
| inQ | 32×80 = 2,560 bits | 1×64 = 64 bits | Depth-1 pipeline FIFO |
| shorOut0 | 64×80 = 5,120 bits | 1×80 (outQ FIFOF) ≈ 160 bits | Depth-2 FIFOF |
| shift_left | 11×80 = 880 bits | 0 bits | Removed: combinational shift |
| shift_right | 11×80 = 880 bits | 0 bits | Removed: combinational shift |
| shift_right2 | 11×80 = 880 bits | 0 bits | Removed: combinational shift |
| barrel_shift (merge) | 11×80 = 880 bits | 0 bits | Removed: was always shift=0 |
| q0, q1, qK (merge) | 3 pipeline FIFOs ≈ 352 bits | 0 bits | Removed: single-cycle processing |
| winQ (merge) | 16×2048 = 32,768 bits | 1×(2×72+2) ≈ 146 bits | Depth-2 output FIFOF |
| coax[8] | 8×256 = 2,048 bits | 8×72 = 576 bits | Exactly sized: P × K² × D |
| Perf counters | 5×32 + 10×16 = 320 bits | 0 bits | Removed |
| Flow counters | 10×16 = 160 bits | 2×16 = 32 bits | Minimal drained tracking |
| **Total data** | **~306,044 bits** | **~17,362 bits** | **~17.6× reduction** |

### K=9, P=64, IC=1024

| Structure | Cleaned | Notes |
|-----------|---------|-------|
| Overlap BRAM | 1024×64 = 65,536 bits | (K-1)*D × IC |
| Window registers | 64×648 = 41,472 bits | P × K² × D |
| Input pipeline | 64×512 ≈ 512 bits | Depth-1 |
| Output pipeline | ~83 kbits | Depth-2 (data + valid) |
| **Total data** | **~190 kbits** | |

### Shared Column Buffer Savings (not applied)

The current design uses P independent window registers of K²×D bits each. A shared column buffer would hold only K columns of P×K×D bits (the sliding window over the aggregate), reducing per-window state from K²×D to K×D bits. For K=3, P=8: savings = 8 × (72-24) = 384 bits (19% of coax). For K=9, P=64: savings = 64 × (648-72) = 36,864 bits (89% of coax). This optimization was identified but not applied, per the task scope.

## Differences from the Piccolo RTL

| # | Change | Reason |
|---|--------|--------|
| 1 | Removed 4 barrel shifter pipelines (10 stages each, 3,520 data bits) | Shifts are config-time constants; replaced with combinational wiring |
| 2 | Removed `inQ` (32-deep), `shorOut0` (64-deep), `winQ` (16-deep) | Replaced with depth-1/2 pipeline FIFOs |
| 3 | Removed `q0`, `q1`, `qK` merge pipeline stages | Column extraction is now single-cycle |
| 4 | Removed performance counters (`rg_busy`, `rg_idle`, etc.) and `pw_active` wires | Not needed in standalone core; testbench counts externally |
| 5 | Removed unused config registers (`kernel`, `mx`, `bx`) | Never read in the original |
| 6 | Removed `fl_*` flow counters (10 × 16 bits) | Replaced with 2 counters for `drained` |
| 7 | Overlap BRAM sized exactly: (K_MAX-1)*D × IC_MAX | Original used 4096-entry BRAM FIFO (generated as 8192) with 32-bit words |
| 8 | Window registers sized exactly: K_MAX² × D per lane | Original used 256-bit OutBits regardless of K |
| 9 | Input carries exactly P elements (P*D bits) | Original padded to (P+K-1)*D bits |
| 10 | Runtime K, P, I_c | Original fixed K, P at generation time |
| 11 | General P < K fill for all F = ceil((K-1)/P) | Original supported only F=1 |
| 12 | Added per-lane valid mask on output | Original had no lane validity signal |
| 13 | BRAM uses `mkBRAMCore2` (true dual-port) instead of `mkSizedBRAMFIFOF` | Direct addressing, no FIFO overhead |
| 14 | No $display in core or hardware | Original had none; testbench only |

## Differences from Section 4 of the Paper

| Item | Paper | Cleaned RTL |
|------|-------|-------------|
| Column extraction | SHOR tree | Direct indexing (same as Piccolo; generator comment says "paper SHOR tree" but code is `x[j] = l1[i+j]`) |
| K, P configurability | Runtime 8-bit kernel register | Runtime with Bit#(K_BITS), Bit#(P_BITS) sized to the max |
| Merge shifter | Part of the SHOR tree | Removed (was always configured to 0 in all callers) |

## Realignment Stages

| Instance | Original stages | Cleaned | Justification |
|----------|----------------|---------|---------------|
| shift_left (mkLine) | 10 pipeline stages | 0 (combinational) | Fixed config-time shift: (K-1)*D bits |
| shift_right (mkLine) | 10 pipeline stages | 0 (removed) | Used only in P≥K first sweep; overlap extraction is now combinational |
| shift_right2 (mkLine) | 10 pipeline stages | 0 (removed) | Overlap write-back extracted from aggregate combinationally |
| barrel_shift (mkMerge) | 10 pipeline stages | 0 (removed) | Always configured to shift=0 |

## Minimum Supported I_c

The minimum is `K + 1` (same as the original), because the overlap BRAM needs at least K+1 entries to avoid a read-during-write hazard on the same address within one sweep. At `I_c = K + 1`, consecutive BRAM reads and writes are always to different addresses within a sweep, and writes from one sweep are separated by at least `I_c` cycles from the read in the next sweep.

## BSC Flags Used

```bash
bsc -verilog -u -g mkHardware +RTS -K2000M -RTS \
    -steps-max-intervals 1600000 \
    -no-warn-action-shadowing \
    -cpp -Xcpp "-I."
```

Confirmed with `bsc -help`:
- `-verilog`: target Verilog output
- `-u`: recursive compile
- `-g`: top module
- `+RTS -K2000M -RTS`: increase BSC stack for large elaboration
- `-steps-max-intervals`: increase step limit for large designs
- `-no-warn-action-shadowing`: suppress G0010 urgency warnings (rules are mutually exclusive by guards)
- `-cpp -Xcpp "-I."`: use C preprocessor with include path for params.bsvh

For simulation: `-sim` replaces `-verilog`, and `-e mkTbCore -o exe_sim` for linking.

## Statement

These checks do not replace a Vivado synthesis run. No synthesis was run. Area, BRAM, frequency, and power numbers are not reported.
