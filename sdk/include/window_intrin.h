/* Window FU host API — Near_Mem-class POC via custom-0 win.* (.insn).
 *
 * Encoding (R-type, opcode custom-0 = 0x0B):
 *   funct3 0 = win.cfg
 *   funct3 2 = win.get     rd=chunk (32-bit; 3× per 9-byte window)
 *   funct3 3 = win.stat    rs1=sel, rd=value
 *   funct3 5 = win.start   rs1=base rs2=count (non-blocking D$ beat stream)
 *   funct3 1,4,6,7 = illegal instruction trap
 *     sel 0 ready, 1 lbusy, 2 lidle, 3 lfull, 4 mbusy, 5 midle,
 *         6 lputs, 7 mwins, 8 clear_perf,
 *         9 unused (returns 0; summation is not in the window buffer),
 *         10 drain-status: bit0 = window ready to drain, bit1 = win.get ready,
 *            bits[31:8] = rg_win_count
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

/* Buffers with runtime K and W (wb_reconf): K in rs1, W in rs2. Valid if K is 3,
 * 5, 7 or 9 and K+1 <= W <= 2048. Otherwise the buffer is still reset for a new
 * frame and keeps its K and W, which is also what __win_cfg does (x0, x0). */
static inline void __win_cfg_kw(unsigned k, unsigned w)
{
    __asm__ volatile (".insn r 0x0B, 0, 0, x0, %0, %1"
                      : : "r"(k), "r"(w) : "memory");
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

/* Mode 2: FU streams count packed 64-bit beats from base via D$. */
static inline void __win_start(const void *base, unsigned count)
{
    __asm__ volatile (".insn r 0x0B, 5, 0, x0, %0, %1"
                      : : "r"(base), "r"(count) : "memory");
}

/* The next 32 bits of the current window. A window has ceil(K*K/4) of them. */
static inline uint32_t __win_get_chunk(void)
{
    uint32_t w;
    __asm__ volatile (".insn r 0x0B, 2, 0, %0, x0, x0" : "=r"(w));
    return w;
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
