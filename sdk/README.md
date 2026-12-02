# Piccolo bare-metal SDK

Makes Piccolo Verilator feel closer to “compile and run” on a host: one compile wrapper, one run wrapper, UART print, and `tohost` exit.

This is **not** Linux. It is a small board-support package for the stock Bluespec testbench (RAM at `0x80000000`, UART at `0xC0000000`).

## Layout

| Path | Role |
| --- | --- |
| `crt0.S` | `_start` → set SP → `main` → `piccolo_exit` |
| `link.ld` | Place image in testbench RAM |
| `syscalls.c` / `include/piccolo.h` | UART I/O, `printf`-lite, exit/`tohost`, `_sbrk` |
| `piccolo-clang` | Clang wrapper (default **RV32IMAC**) |
| `piccolo-run` | `elf_to_hex` + `exe_HW_sim +tohost` |
| `examples/hello.c` | Smoke test |

## Prerequisites

- Built simulator: `../builds/RV32ACIMU_Piccolo_verilator/exe_HW_sim`
- Clang with RISC-V + LLD (defaults to `/Users/ziaulchoudhury/llvm-src/build/bin/clang` if present)
- `elf_to_hex` from `../Tests/elf_to_hex/` (preferred) or `~/Tooba/Tests/elf_to_hex/`

## Quick start

```sh
cd Piccolo/sdk
chmod +x piccolo-clang piccolo-run   # once
./piccolo-clang examples/hello.c -o examples/hello.elf
./piccolo-run examples/hello.elf
```

Expected UART line: `a+b=42`, then simulator `PASS`.

## Writing programs

```c
#include "piccolo.h"

int main(void) {
    piccolo_printf("hello %d\n", 1);
    piccolo_pass();   /* or return 0; crt0 calls piccolo_exit */
}
```

Do **not** rely on hosted libc (`fopen`, full `printf`, etc.) unless you bring your own and wire syscalls.

## Environment overrides

| Variable | Meaning |
| --- | --- |
| `PICCOLO_CLANG` | Path to clang |
| `PICCOLO_TARGET` / `MARCH` / `MABI` | Default `riscv32-unknown-elf` / `rv32imac` / `ilp32` |
| `PICCOLO_BUILD` | Verilator build dir |
| `PICCOLO_ELF_TO_HEX` | Path to `elf_to_hex` |
| `PICCOLO_VERBOSITY` | Default `+v0` |

For an **RV64** Piccolo build later:

```sh
export PICCOLO_TARGET=riscv64-unknown-elf PICCOLO_MARCH=rv64gc PICCOLO_MABI=lp64d
export PICCOLO_BUILD=../builds/RV64ACDFIMSU_Piccolo_verilator
# rebuild that simulator first, then compile/run as above
```
