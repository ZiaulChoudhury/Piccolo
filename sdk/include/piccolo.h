#ifndef PICCOLO_SDK_H
#define PICCOLO_SDK_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/* UART console (0xC0000000 in the Bluespec testbench). */
void piccolo_putc(char c);
void piccolo_puts(const char *s);
int piccolo_printf(const char *fmt, ...);

/* riscv-tests style: write non-zero to tohost; 1 == PASS. */
void piccolo_exit(int code) __attribute__((noreturn));
void piccolo_pass(void) __attribute__((noreturn));
void piccolo_fail(int code) __attribute__((noreturn));

/* Minimal libc-ish hooks used by freestanding programs / some libcs. */
int _write(int fd, const void *buf, size_t count);
void *_sbrk(ptrdiff_t incr);
void _exit(int code) __attribute__((noreturn));

#ifdef __cplusplus
}
#endif

#endif
