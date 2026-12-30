#!/usr/bin/env python3
"""Convert a 32-bit little-endian RISC-V ELF into Piccolo's Mem.hex and symbol_table.txt.
Usage: elf_to_hex.py <prog.elf> <Mem.hex>
Writes symbol_table.txt to the cwd. The image covers the 1 MB of sdk/link.ld."""
import struct, sys

BASE, SIZE, W = 0x80000000, 0x100000, 32
elf = open(sys.argv[1], "rb").read()
assert elf[:6] == b"\x7fELF\x01\x01", "need a 32-bit little-endian ELF"
assert struct.unpack_from("<H", elf, 18)[0] == 243, "need a RISC-V ELF"
shoff = struct.unpack_from("<I", elf, 32)[0]
shentsize, shnum = struct.unpack_from("<HH", elf, 46)
# name, type, flags, addr, offset, size, link, info, align, entsize
secs = [struct.unpack_from("<10I", elf, shoff + i * shentsize) for i in range(shnum)]
mem, top, syms = bytearray(0x100000), 0, {}
for _, typ, flags, addr, off, size, link, _, _, _ in secs:
    if typ in (1, 8, 14, 15) and flags & 7 and size:
        assert BASE <= addr and addr + size <= BASE + SIZE, hex(addr)
        lo = addr - BASE
        top = max(top, lo + size)
        if top > len(mem):
            mem.extend(bytes(top - len(mem)))
        if typ != 8:
            mem[lo:lo + size] = elf[off:off + size]
    elif typ == 2:
        strtab = secs[link][4]
        for i in range(size // 16):
            name, val = struct.unpack_from("<II", elf, off + 16 * i)
            end = elf.index(b"\0", strtab + name)
            syms[elf[strtab + name:end].decode()] = val
assert "tohost" in syms, "no tohost symbol"
with open("symbol_table.txt", "w") as f:
    for s in ("_start", "exit", "tohost", "power_marker"):
        if s in syms:
            f.write(f"{s:<14}0x{syms[s]:x}\n")
mem.extend(bytes(W))
with open(sys.argv[2], "w") as f:
    f.write("@0000000\n")
    for a in range(0, top, W):
        f.write(mem[a:a + W][::-1].hex() + "\n")
