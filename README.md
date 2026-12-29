# Piccolo with a window buffer (`release-one`)

A cleaned RV32ACIMU [Piccolo](https://github.com/bluespec/Piccolo) core with a window buffer in Stage 2. The window buffer reads image strips from the D-cache and hands KxK pixel windows to software through four custom instructions. A regression suite will be added once the core is validated.

## Layout

| Path | Contents |
|---|---|
| `src_Core/` | Processor: CPU, ISA, register files, caches, PLIC, near-memory IO, debug module. `CPU/WindowBuffer.bsv` wraps the window buffer. |
| `src_Testbench/` | Simulation SoC around the core: top level, fabric, memory, boot ROM, UART, and the AXI4 types and SoC map the core imports. |
| `src_bsc_lib_RTL/` | Bluespec library Verilog that Verilator needs. |
| `window_poc/` | Window-buffer generator and its source templates. |
| `builds/Resources/` | Verilator driver and configuration files. |
| `doc/` | Known limits. |

## Required tools

- `bsc`, the Bluespec compiler (tested with 2023.01)
- Verilator 5 (tested with 5.042)
- Python 3, `make`, and a C++ compiler

Running a program also needs a RISC-V compiler and Bluespec's `elf_to_hex`. Neither is part of this branch.

## Build

```sh
make                    # default: W=16 K=3 P=8
make W=16 K=3 P=4       # another configuration
make rtl                # Verilog only
make clean
```

| Parameter | Meaning |
|---|---|
| `W` | Image width in pixels |
| `K` | Window size, KxK |
| `P` | Rows per input strip |

Each configuration builds in its own folders, so changing W, K or P never reuses old files:

- `build/wb_W<W>_k<K>_p<P>/`: generated window-buffer sources
- `build/sim_W<W>_k<K>_p<P>/`: `Verilog_RTL/` and the simulator, `exe_HW_sim`

The simulator loads `Mem.hex` from the current folder: `exe_HW_sim +v0 +tohost`.

## Configurations

Supported range: 8-bit pixels, K from 2 to 5, W from K+1 to 1023, P from K to 32, or P = K-1. `(P+K-1)*8` must be at least 32. The generator rejects anything else and prints the reason. See [doc/known_limits.md](doc/known_limits.md).

Validated in the SoC (W, K, P):

- Same results and cycle counts as `main` with the throughput fix: (16, 3, 4), (16, 3, 8), (16, 3, 16), (16, 5, 8), (32, 5, 16)
- Correct windows, not compared with `main`: (16, 3, 2), (16, 5, 4), (15, 3, 3), (15, 3, 5), (16, 4, 4), (16, 2, 4), (16, 4, 8), (64, 3, 32)

Other configurations in the supported range are built the same way but have not been run in the SoC.

## Window instructions

R-type, opcode custom-0 (`0x0B`). Other `funct3` values trap as illegal instructions.

| funct3 | Instruction | rs1 | rs2 | rd | Action |
|---|---|---|---|---|---|
| `000` | `win.cfg` | - | - | x0 | Reset and configure the window buffer. Waits for a running stream to finish. |
| `010` | `win.get` | - | - | data | Read the next 32 bits of the current window. Waits until a window is ready. |
| `011` | `win.stat` | selector | - | value | Read a status value or counter. |
| `101` | `win.start` | base | count | x0 | Stream `count` 64-bit beats from `base` through the D-cache. Retires without waiting for the stream. |

One window takes `ceil(K*K/4)` `win.get` instructions. Pixels come out column by column from right to left, and top to bottom within a column, lowest byte first.

Input format: the image is split into strips of P rows. Each strip is stored column by column. One column takes `ceil(P/8)` beats, top row in the lowest byte, and unused bytes must be zero. `base` must be 8-byte aligned. Issue `win.cfg` before each image, after reading all windows of the previous one; otherwise the core can hang.

| `win.stat` selector | Value |
|---|---|
| 0 | bit 0: `mkLine` can accept a strip; bit 1: `win.get` will not wait |
| 1, 2, 3 | `mkLine` busy, idle and input-full cycles |
| 4, 5 | `mkMerge` busy and idle cycles |
| 6 | Strip columns accepted by `mkLine` |
| 7 | Beats taken from `mkMerge` |
| 8 | Clears the counters above; returns 0 |
| 9 | Unused; returns 0 |
| 10 | bits 0 and 1: `win.get` will not wait; bits 31:8: windows produced since `win.cfg` |
| 11 | 1 when the counters are frozen after the last window |
| 12 | 1 when the stream is complete and the counters are frozen |
| 13 | XOR of all 32-bit words streamed since `win.start` |

## License

See [LICENSE](LICENSE). Piccolo is Copyright (c) Bluespec, Inc.
