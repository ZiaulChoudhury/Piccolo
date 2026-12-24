/* Window FU host API — Near_Mem-class POC via custom-0 win.* (.insn).
 *
 * Encoding (R-type, opcode custom-0 = 0x0B):
 *   funct3 0 = win.cfg
 *   funct3 1 = win.put     rs1=lo rs2=hi
 *   funct3 2 = win.get     rd=chunk
 *   funct3 3 = win.stat    rs1=sel, rd=value
 *   funct3 4 = win.putptr  rs1=&{lo,hi}  (FU loads strip via D$)
 *   funct3 5 = win.start   rs1=base rs2=count (autonomous D$ strip stream)
 *   funct3 6 = win.preload rs1=base rs2=count (D$ → local strip SRAM)
 *   funct3 7 = win.lstart  rs2=count (local SRAM → mkLine, no D$)
 *     sel 0 ready, 1 lbusy, 2 lidle, 3 lfull, 4 mbusy, 5 midle,
 *         6 lputs, 7 mwins, 8 clear_perf, 9 pop window-sum, 10 sum-status,
 *         11 perf-frozen (1 once line+merge drained after the last feed)
 *         12 stream-complete: win.start D$ stream finished AND freeze fired
 *         13 beat XOR: running XOR of every mem_rsp beat (lo^hi), cleared at launch
 */
#ifndef WINDOW_INTRIN_H
#define WINDOW_INTRIN_H

#include <stdint.h>

#ifndef WIN_K
#define WIN_K 3
#endif
#ifndef WIN_P
#define WIN_P 4
#endif
#ifndef WIN_W
#define WIN_W 4
#endif

static inline void __win_cfg(int k, int p, int width)
{
    (void)k;
    (void)p;
    (void)width;
    __asm__ volatile (".insn r 0x0B, 0, 0, x0, x0, x0" ::: "memory");
}

static inline unsigned __win_stat_sel(unsigned sel)
{
    unsigned st;
    __asm__ volatile (".insn r 0x0B, 3, 0, %0, %1, x0"
                      : "=r"(st) : "r"(sel));
    return st;
}

static inline void __win_clear_perf(void)
{
    (void)__win_stat_sel(8);
}

static inline unsigned __win_stat(void)
{
    return __win_stat_sel(0);
}

/* Spin until the FU freezes busy/idle after a feed; returns 0 on timeout. */
static inline int __win_wait_frozen(unsigned long max_polls)
{
    unsigned long i;
    for (i = 0; i < max_polls; i++)
        if (__win_stat_sel(11) & 1u)
            return 1;
    return 0;
}

/* Non-blocking win.start completion: stream done and freeze fired (sel 12). */
static inline int __win_stream_complete(void)
{
    return (__win_stat_sel(12) & 1u) ? 1 : 0;
}

static inline unsigned __win_beat_xor(void)
{
    return __win_stat_sel(13);
}

/* Already-packed strip words — for preprocessed strip lists (tight feed). */
static inline void __win_put_words(uint32_t lo, uint32_t hi)
{
    __asm__ volatile (".insn r 0x0B, 1, 0, x0, %0, %1"
                      : : "r"(lo), "r"(hi) : "memory");
}

/* Mode 1: FU loads one packed strip {lo,hi} from D$ at addr. */
static inline void __win_putptr(const void *strip8)
{
    __asm__ volatile (".insn r 0x0B, 4, 0, x0, %0, x0"
                      : : "r"(strip8) : "memory");
}

/* Mode 2: FU streams count packed strips from base via D$. */
static inline void __win_start(const void *base, unsigned count)
{
    __asm__ volatile (".insn r 0x0B, 5, 0, x0, %0, %1"
                      : : "r"(base), "r"(count) : "memory");
}

/* Fill FU-local strip SRAM from DRAM via D$ (untimed / before clear_perf). */
static inline void __win_preload(const void *base, unsigned count)
{
    __asm__ volatile (".insn r 0x0B, 6, 0, x0, %0, %1"
                      : : "r"(base), "r"(count) : "memory");
}

/* Stream count strips from local SRAM into mkLine (no D$). */
static inline void __win_lstart(unsigned count)
{
    __asm__ volatile (".insn r 0x0B, 7, 0, x0, x0, %0"
                      : : "r"(count) : "memory");
}

static inline void __win_put(const void *strip, int h)
{
    const uint8_t *s = (const uint8_t *)strip;
    uint32_t lo = 0, hi = 0;
    int n = h < 6 ? h : 6;
    int i;
    for (i = 0; i < n && i < 4; i++)
        lo |= ((uint32_t)s[i]) << (8 * i);
    for (; i < n; i++)
        hi |= ((uint32_t)s[i]) << (8 * (i - 4));
    __win_put_words(lo, hi);
}

static inline void __win_get(void *dst, int p)
{
    uint8_t *out = (uint8_t *)dst;
    uint32_t w0, w1, w2;
    int i;
    (void)p;
    __asm__ volatile (".insn r 0x0B, 2, 0, %0, x0, x0" : "=r"(w0));
    __asm__ volatile (".insn r 0x0B, 2, 0, %0, x0, x0" : "=r"(w1));
    __asm__ volatile (".insn r 0x0B, 2, 0, %0, x0, x0" : "=r"(w2));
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

#endif /* WINDOW_INTRIN_H */
