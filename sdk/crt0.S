.section .text.start
.globl _start
_start:
    la sp, _stack_top
    call main
    /* main returned: treat as exit(code) in a0 */
    j piccolo_exit
