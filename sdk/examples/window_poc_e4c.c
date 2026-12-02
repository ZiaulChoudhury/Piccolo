/* Experiment E4c — unrolled .insn win.put (+1 nop). after_feed idle snap.
 * Reproduce: see piccolo_experiments.md §6.
 */
#include "piccolo.h"
#include "window_intrin.h"

#define IMG 4
#define K   3
#define P   4
#define NWIN ((IMG - K + 1) * (IMG - K + 1))
#define NSTRIP IMG

typedef struct {
    uint32_t lo;
    uint32_t hi;
} packed_strip_t;

static uint8_t image[IMG][IMG];
static packed_strip_t strips[NSTRIP];

static const uint8_t golden[NWIN][9] = {
    { 3, 6, 9,  2, 4, 6,  1, 2, 3 },
    { 6, 9,12,  4, 6, 8,  2, 3, 4 },
    { 4, 8,12,  3, 6, 9,  2, 4, 6 },
    { 8,12,16,  6, 9,12,  4, 6, 8 },
};

static void fill_image(void)
{
    int r, c;
    for (r = 0; r < IMG; r++)
        for (c = 0; c < IMG; c++)
            image[r][c] = (uint8_t)(((r + 1) * (c + 1)) % 100);
}

static void preprocess_strips(void)
{
    int c, i;
    for (c = 0; c < NSTRIP; c++) {
        uint32_t lo = 0, hi = 0;
        for (i = 0; i < P && i < 4; i++)
            lo |= ((uint32_t)image[i][c]) << (8 * i);
        for (; i < P; i++)
            hi |= ((uint32_t)image[i][c]) << (8 * (i - 4));
        strips[c].lo = lo;
        strips[c].hi = hi;
    }
}

static int win_eq(const uint8_t *got, const uint8_t *exp)
{
    int i;
    for (i = 0; i < 9; i++)
        if (got[i] != exp[i])
            return 0;
    return 1;
}

static inline unsigned long rdcycle(void)
{
    unsigned long c;
    __asm__ volatile ("rdcycle %0" : "=r"(c));
    return c;
}

/* Four win.put back-to-back; force-inlined so no call/prologue between puts. */
static inline __attribute__((always_inline)) void
feed_strips_asm(uint32_t l0, uint32_t h0,
                uint32_t l1, uint32_t h1,
                uint32_t l2, uint32_t h2,
                uint32_t l3, uint32_t h3)
{
    /* One nop between puts: pure back-to-back drops puts (sticky DONE race). */
    __asm__ volatile (
        ".insn r 0x0B, 1, 0, x0, %0, %1\n\t"
        "nop\n\t"
        ".insn r 0x0B, 1, 0, x0, %2, %3\n\t"
        "nop\n\t"
        ".insn r 0x0B, 1, 0, x0, %4, %5\n\t"
        "nop\n\t"
        ".insn r 0x0B, 1, 0, x0, %6, %7\n\t"
        :
        : "r"(l0), "r"(h0), "r"(l1), "r"(h1),
          "r"(l2), "r"(h2), "r"(l3), "r"(h3)
        : "memory"
    );
}

int main(void)
{
    uint8_t win[16];
    int n;
    unsigned long t0, t1, t_feed, t_get;
    unsigned lbusy_f, lidle_f, mbusy_f, midle_f, lputs_f;
    unsigned lbusy, lidle, lfull, mbusy, midle, lputs, mwins;
    uint32_t l0, h0, l1, h1, l2, h2, l3, h3;

    fill_image();
    preprocess_strips();

    l0 = strips[0].lo; h0 = strips[0].hi;
    l1 = strips[1].lo; h1 = strips[1].hi;
    l2 = strips[2].lo; h2 = strips[2].hi;
    l3 = strips[3].lo; h3 = strips[3].hi;

    piccolo_printf("window_poc: cfg (unrolled asm feed)\n");
    __win_cfg(K, P, IMG);
    __win_clear_perf();

    t0 = rdcycle();
    feed_strips_asm(l0, h0, l1, h1, l2, h2, l3, h3);
    t1 = rdcycle();
    t_feed = t1 - t0;

    lbusy_f = __win_stat_sel(1);
    lidle_f = __win_stat_sel(2);
    mbusy_f = __win_stat_sel(4);
    midle_f = __win_stat_sel(5);
    lputs_f = __win_stat_sel(6);

    t0 = rdcycle();
    for (n = 0; n < NWIN; n++) {
        __win_get(win, 1);
        if (!win_eq(win, golden[n])) {
            piccolo_printf("win[%d] FAIL got=", n);
            {
                int i;
                for (i = 0; i < 9; i++)
                    piccolo_printf("%d ", (int)win[i]);
            }
            piccolo_printf("\n");
            piccolo_fail(3 + n);
        }
        piccolo_printf("win[%d] OK\n", n);
    }
    t1 = rdcycle();
    t_get = t1 - t0;

    lbusy = __win_stat_sel(1);
    lidle = __win_stat_sel(2);
    lfull = __win_stat_sel(3);
    mbusy = __win_stat_sel(4);
    midle = __win_stat_sel(5);
    lputs = __win_stat_sel(6);
    mwins = __win_stat_sel(7);

    piccolo_printf("window_poc: PASS (unrolled asm)\n");
    piccolo_printf("cycles: feed=%d get=%d\n", (int)t_feed, (int)t_get);
    piccolo_printf("after_feed: line busy=%d idle=%d puts=%d\n",
                   (int)lbusy_f, (int)lidle_f, (int)lputs_f);
    piccolo_printf("after_feed: merge busy=%d idle=%d\n",
                   (int)mbusy_f, (int)midle_f);
    piccolo_printf("after_get: line busy=%d idle=%d full=%d puts=%d\n",
                   (int)lbusy, (int)lidle, (int)lfull, (int)lputs);
    piccolo_printf("after_get: merge busy=%d idle=%d wins=%d\n",
                   (int)mbusy, (int)midle, (int)mwins);
    piccolo_pass();
    return 0;
}
