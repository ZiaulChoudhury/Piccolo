# Window ISA (`win.*`) — Piccolo Near_Mem-class POC

Opcode: RISC-V **custom-0** = `7'b0001011` (`0x0B`). Encoding: **R-type**.

| funct3 | Mnemonic | rs1 | rs2 | rd | Behavior |
|--------|----------|-----|-----|----|----------|
| `000` | `win.cfg` | — | — | x0 | Soft-reset + configure mkLine/mkMerge from `params.bsvh` |
| `001` | `win.put` | lo (bytes 0..3) | hi (bytes 4..) | x0 | Push strip; stalls until `put_ready` |
| `010` | `win.get` | — | — | chunk | One 32-bit window chunk; stalls until ready (3× per 9-byte window) |
| `011` | `win.stat` | — | — | status | bit0=`put_ready`, bit1=`get_ready` (non-blocking) |

Illegal funct3 → illegal-instruction trap.

C API: `sdk/include/window_intrin.h` (`__win_cfg` / `__win_put` / `__win_get` / `__win_stat`) via GNU `.insn r`.

Hardware: `src_Core/CPU/Window_Box.bsv` in Stage2 (`-D ISA_WIN`).
