/* Window FU host API — Piccolo POC (MMIO at accel0).
 *
 * Build selects lb_4x4_k3_p4 (MEMIN=48) or lb_4x4_k3_p2 (MEMIN=32).
 */
#ifndef WINDOW_INTRIN_H
#define WINDOW_INTRIN_H

#include <stdint.h>

#ifndef WINDOW_BASE
#define WINDOW_BASE 0xC0002000u
#endif

#define WIN_CTRL   (*(volatile uint32_t *)(WINDOW_BASE + 0x00))
#define WIN_STATUS (*(volatile uint32_t *)(WINDOW_BASE + 0x04))
#define WIN_CFG_K  (*(volatile uint32_t *)(WINDOW_BASE + 0x08))
#define WIN_CFG_P  (*(volatile uint32_t *)(WINDOW_BASE + 0x0C))
#define WIN_CFG_W  (*(volatile uint32_t *)(WINDOW_BASE + 0x10))
#define WIN_PUT_LO (*(volatile uint32_t *)(WINDOW_BASE + 0x18))
#define WIN_PUT_HI (*(volatile uint32_t *)(WINDOW_BASE + 0x1C))
#define WIN_GET    (*(volatile uint32_t *)(WINDOW_BASE + 0x24))
#define WIN_CTR    (*(volatile uint32_t *)(WINDOW_BASE + 0x28))
#define WIN_CSUM   (*(volatile uint32_t *)(WINDOW_BASE + 0x2C))
#define WIN_WCTR   (*(volatile uint32_t *)(WINDOW_BASE + 0x30))
#define WIN_LBUSY  (*(volatile uint32_t *)(WINDOW_BASE + 0x34))
#define WIN_LIDLE  (*(volatile uint32_t *)(WINDOW_BASE + 0x38))
#define WIN_LFULL  (*(volatile uint32_t *)(WINDOW_BASE + 0x3C))
#define WIN_MBUSY  (*(volatile uint32_t *)(WINDOW_BASE + 0x40))
#define WIN_MIDLE  (*(volatile uint32_t *)(WINDOW_BASE + 0x44))
#define WIN_LPUTS  (*(volatile uint32_t *)(WINDOW_BASE + 0x48))
#define WIN_MWINS  (*(volatile uint32_t *)(WINDOW_BASE + 0x4C))

static inline void __win_cfg(int k, int p, int width)
{
    (void)k;
    (void)p;
    (void)width;
    WIN_CTRL = 1;
}

static inline void __win_clear_perf(void)
{
    WIN_CTRL = 2;
}

/* Pack vertical strip: LO always; HI if more than 4 bytes (P=4 pad path). */
static inline void __win_put(const void *strip, int h)
{
    const uint8_t *s = (const uint8_t *)strip;
    uint32_t lo = 0, hi = 0;
    int n = h < 6 ? h : 6;
    int i;
    while (!(WIN_STATUS & 1))
        ;
    for (i = 0; i < n && i < 4; i++)
        lo |= ((uint32_t)s[i]) << (8 * i);
    for (; i < n; i++)
        hi |= ((uint32_t)s[i]) << (8 * (i - 4));
    WIN_PUT_LO = lo;
    WIN_PUT_HI = hi;
}

static inline void __win_get(void *dst, int p)
{
    uint8_t *out = (uint8_t *)dst;
    uint32_t w0, w1, w2;
    int i;
    (void)p;
    while (!(WIN_STATUS & 2))
        ;
    w0 = WIN_GET;
    w1 = WIN_GET;
    w2 = WIN_GET;
    out[0] = (uint8_t)(w0);
    out[1] = (uint8_t)(w0 >> 8);
    out[2] = (uint8_t)(w0 >> 16);
    out[3] = (uint8_t)(w0 >> 24);
    out[4] = (uint8_t)(w1);
    out[5] = (uint8_t)(w1 >> 8);
    out[6] = (uint8_t)(w1 >> 16);
    out[7] = (uint8_t)(w1 >> 24);
    out[8] = (uint8_t)(w2);
    for (i = 9; i < 16; i++)
        out[i] = 0;
}

static inline unsigned __win_stat(void)
{
    return (unsigned)WIN_STATUS;
}

#endif /* WINDOW_INTRIN_H */
