# Piccolo setup in this workspace

Working tree: [ZiaulChoudhury/Piccolo](https://github.com/ZiaulChoudhury/Piccolo) (`origin`).  
Upstream Bluespec core: [bluespec/Piccolo](https://github.com/bluespec/Piccolo) (`upstream` remote).

3-stage in-order RV32/RV64. Window-buffer Part II work lives under `window_poc/`, `sdk/`, and `piccolo_experiments.md`. Toooba (if needed) is at `~/Tooba`, outside this `processor/` workspace.

## Prerequisites

- Bluespec `bsc` (to regenerate RTL)
- Verilator 5.x
- RISC-V Clang for bare-metal ELFs (`riscv32`/`riscv64-unknown-elf` as needed)

On macOS, install libelf (`brew install libelf`). Prefer building `Tests/elf_to_hex` here; fallback: `~/Tooba/Tests/elf_to_hex/elf_to_hex`.

## Build the simulator

Default embedded configuration (RV32ACIMU):

```sh
cd builds/RV32ACIMU_Piccolo_verilator
make simulator
```

Linux-capable RV64 (optional):

```sh
cd builds/RV64ACDFIMSU_Piccolo_verilator
make simulator
```

`builds/Resources/Include_verilator.mk` includes `--no-timing` for Verilator 5.

## Run an ISA test

```sh
cd builds/RV32ACIMU_Piccolo_verilator
make test
# or
make TEST=rv32ui-p-add test VERBOSITY=+v0
```

## Bare-metal SDK (recommended)

Use `sdk/` so you do not hand-roll crt0 / linker / `elf_to_hex` each time:

```sh
cd sdk
./piccolo-clang examples/hello.c -o examples/hello.elf
./piccolo-run examples/hello.elf
```

See [`sdk/README.md`](sdk/README.md).

## Run a custom ELF (manual)

From a verilator build directory, convert then simulate:

```sh
../../Tests/elf_to_hex/elf_to_hex /path/to/prog.elf Mem.hex
./exe_HW_sim +v0 +tohost
```

Prefer the SDK (`sdk/`). If `elf_to_hex` misbehaves, try `~/Tooba/Tests/elf_to_hex/elf_to_hex`.

For RV32 programs without the SDK, compile with `--target=riscv32-unknown-elf -march=rv32imac -mabi=ilp32`.

## Help

```sh
make -C builds/RV32ACIMU_Piccolo_verilator help
```