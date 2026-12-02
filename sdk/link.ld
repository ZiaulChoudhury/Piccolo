OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
    ram (rwx) : ORIGIN = 0x80000000, LENGTH = 1M
}

SECTIONS
{
    .text : {
        *(.text.start)
        *(.text .text.*)
    } > ram

    .rodata : {
        *(.rodata .rodata.*)
    } > ram

    .data : {
        *(.data .data.*)
    } > ram

    .bss : {
        *(.bss .bss.*)
        *(COMMON)
    } > ram

    . = ALIGN(16);
    _end = .;
    _heap_start = .;

    . = ALIGN(16);
    . += 0x4000;
    _stack_top = .;
}
