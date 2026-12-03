# Window ISA (`win.*`) — Piccolo Near_Mem-class POC

Opcode: RISC-V **custom-0** = `7'b0001011` (`0x0B`). Encoding: **R-type**.

| funct3 | Mnemonic | rs1 | rs2 | rd | Behavior |
|--------|----------|-----|-----|----|----------|
| `000` | `win.cfg` | — | — | x0 | Soft-reset + configure mkLine/mkMerge from `params.bsvh` |
| `001` | `win.put` | lo (bytes 0..3) | hi (bytes 4..) | x0 | Push strip from GPRs; stalls until `put_ready` |
| `010` | `win.get` | — | — | chunk | One 32-bit window chunk; stalls until ready (3× per 9-byte window) |
| `011` | `win.stat` | sel | — | value | Perf/status (see below) |
| `100` | `win.putptr` | `&{lo,hi}` | — | x0 | Load one packed strip from D$, then put |
| `101` | `win.start` | base | count | x0 | Stream `count` packed strips from D$ (`base + i*8`), put each |
| `110` | `win.preload` | base | count | x0 | Fill local strip SRAM from D$ (`base + i*8`); no `mkLine` put |
| `111` | `win.lstart` | — | count | x0 | Put strips `0..count-1` from local SRAM; **no D$** |

`win.stat` sel: 0 ready bits, 1 lbusy, 2 lidle, 3 lfull, 4 mbusy, 5 midle, 6 lputs, 7 mwins, 8 clear_perf.

**Efficiency protocol (private SRAM):** `win.cfg` → `win.preload` → `win.stat` clear_perf → timed `win.lstart` → read busy/idle.  
`eff% = (M/N)/P*100` with `M=(IMG-K+1)^2`, `N=line_busy+line_idle` (frozen after last put drains).

Illegal funct3 → illegal-instruction trap.

C API: `sdk/include/window_intrin.h` via GNU `.insn r`.

Hardware: `src_Core/CPU/WindowBuffer.bsv` in Stage2 (`-D ISA_WIN`). D$ strip fetches use the Near_Mem **D$** port through a Stage2 bridge (`win.start` / `win.preload` / `win.putptr`). `win.lstart` feeds `mkLine` from a 64-entry local strip RegFile.
