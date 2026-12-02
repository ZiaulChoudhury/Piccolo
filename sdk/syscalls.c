#include "piccolo.h"

#include <stdarg.h>
#include <stdint.h>

#define UART0 ((volatile unsigned char *)(uintptr_t)0xC0000000u)

/* Simulator watches this symbol when started with +tohost. */
volatile unsigned long long tohost __attribute__((aligned(8))) = 0;

extern char _heap_start;
static char *heap_ptr;

void piccolo_putc(char c)
{
    *UART0 = (unsigned char)c;
}

void piccolo_puts(const char *s)
{
    while (*s)
        piccolo_putc(*s++);
}

static void putu(unsigned long n)
{
    char buf[20];
    int i = 0;

    if (n == 0) {
        piccolo_putc('0');
        return;
    }
    while (n) {
        buf[i++] = (char)('0' + (n % 10ul));
        n /= 10ul;
    }
    while (i)
        piccolo_putc(buf[--i]);
}

static void putx(unsigned long n)
{
    const char *hex = "0123456789abcdef";
    char buf[16];
    int i = 0;

    if (n == 0) {
        piccolo_putc('0');
        return;
    }
    while (n) {
        buf[i++] = hex[n & 0xful];
        n >>= 4;
    }
    while (i)
        piccolo_putc(buf[--i]);
}

int piccolo_printf(const char *fmt, ...)
{
    va_list ap;
    va_start(ap, fmt);
    for (; *fmt; fmt++) {
        if (*fmt != '%') {
            piccolo_putc(*fmt);
            continue;
        }
        fmt++;
        switch (*fmt) {
        case 's': {
            const char *s = va_arg(ap, const char *);
            piccolo_puts(s ? s : "(null)");
            break;
        }
        case 'd': {
            long v = va_arg(ap, int);
            if (v < 0) {
                piccolo_putc('-');
                putu((unsigned long)(-v));
            } else {
                putu((unsigned long)v);
            }
            break;
        }
        case 'u':
            putu(va_arg(ap, unsigned));
            break;
        case 'x':
            putx(va_arg(ap, unsigned));
            break;
        case 'p':
            piccolo_puts("0x");
            putx((unsigned long)(uintptr_t)va_arg(ap, void *));
            break;
        case 'c':
            piccolo_putc((char)va_arg(ap, int));
            break;
        case '%':
            piccolo_putc('%');
            break;
        default:
            piccolo_putc('%');
            piccolo_putc(*fmt);
            break;
        }
    }
    va_end(ap);
    return 0;
}

void piccolo_exit(int code)
{
    /* Host convention: low bit 1 => exit; (code << 1) | 1. PASS uses 1. */
    tohost = (code == 0) ? 1ull : (((unsigned long long)code << 1) | 1ull);
    for (;;)
        ;
}

void piccolo_pass(void)
{
    piccolo_exit(0);
}

void piccolo_fail(int code)
{
    if (code == 0)
        code = 1;
    piccolo_exit(code);
}

void _exit(int code)
{
    piccolo_exit(code);
}

int _write(int fd, const void *buf, size_t count)
{
    const char *p = (const char *)buf;
    size_t i;

    (void)fd;
    for (i = 0; i < count; i++)
        piccolo_putc(p[i]);
    return (int)count;
}

void *_sbrk(ptrdiff_t incr)
{
    if (heap_ptr == 0)
        heap_ptr = &_heap_start;
    char *prev = heap_ptr;
    heap_ptr += incr;
    return prev;
}

/* Stubs so accidental libc references link; not full POSIX. */
int _close(int fd)
{
    (void)fd;
    return -1;
}
int _fstat(int fd, void *st)
{
    (void)fd;
    (void)st;
    return -1;
}
int _isatty(int fd)
{
    (void)fd;
    return 1;
}
int _lseek(int fd, int ptr, int dir)
{
    (void)fd;
    (void)ptr;
    (void)dir;
    return 0;
}
int _read(int fd, void *buf, size_t count)
{
    (void)fd;
    (void)buf;
    (void)count;
    return 0;
}
int _kill(int pid, int sig)
{
    (void)pid;
    (void)sig;
    return -1;
}
int _getpid(void)
{
    return 1;
}
