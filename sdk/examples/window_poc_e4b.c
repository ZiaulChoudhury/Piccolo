/* Experiment E4b — preprocessed strips + timed __win_put_words loop.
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

/* Build the exact strip list the FU will see (offline relative to timed feed). */
static void preprocess_strips(void)
{
    int c, i;
    for (c = 0; c < NSTRIP; c++) {
        uint32_t lo = 0, hi = 0;
        for (i = 0; i < P && i < 4; i++)
            lo |= ((uint32_t)image[i][c]) << (8 * i);
        for (; i < P; i++)
            hi |= ((uint32_t)image[i][c]) << (8 * (i - 4));
        /* MEMIN=48 pad bytes stay 0 in hi[15:0] upper if unused */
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

int main(void)
{
    uint8_t win[16];
    int c, n;
    unsigned long t0, t1, t_feed, t_get;
    unsigned lbusy, lidle, lfull, mbusy, midle, lputs, mwins;

    fill_image();
    preprocess_strips();

    piccolo_printf("window_poc: cfg (preprocessed strips, ISA_WIN)\n");
    __win_cfg(K, P, IMG);
    __win_clear_perf();

    /* Timed feed: only successive win.put from the strip array */
    t0 = rdcycle();
    for (c = 0; c < NSTRIP; c++)
        __win_put_words(strips[c].lo, strips[c].hi);
    t1 = rdcycle();
    t_feed = t1 - t0;

    t0 = rdcycle();
    for (n = 0; n < NWIN; n++)
        __win_get(win, 1);
    t1 = rdcycle();
    t_get = t1 - t0;

    lbusy = __win_stat_sel(1);
    lidle = __win_stat_sel(2);
    lfull = __win_stat_sel(3);
    mbusy = __win_stat_sel(4);
    midle = __win_stat_sel(5);
    lputs = __win_stat_sel(6);
    mwins = __win_stat_sel(7);

    /* Fresh run for golden check */
    __win_cfg(K, P, IMG);
    for (c = 0; c < NSTRIP; c++)
        __win_put_words(strips[c].lo, strips[c].hi);
    for (n = 0; n < NWIN; n++) {
        __win_get(win, 1);
        if (!win_eq(win, golden[n])) {
            piccolo_printf("win[%d] FAIL\n", n);
            piccolo_fail(3 + n);
        }
        piccolo_printf("win[%d] OK\n", n);
    }

    piccolo_printf("window_poc: PASS (preprocessed feed)\n");
    piccolo_printf("cycles: feed=%d get=%d total=%d\n",
                   (int)t_feed, (int)t_get, (int)(t_feed + t_get));
    piccolo_printf("line: busy=%d idle=%d full=%d puts=%d\n",
                   (int)lbusy, (int)lidle, (int)lfull, (int)lputs);
    piccolo_printf("merge: busy=%d idle=%d wins=%d\n",
                   (int)mbusy, (int)midle, (int)mwins);
    piccolo_pass();
    return 0;
}
