/* Experiment E4a — pack strip bytes inside the timed feed loop (__win_put).
 * Reproduce: see piccolo_experiments.md §6.
 */
#include "piccolo.h"
#include "window_intrin.h"

#define IMG 4
#define K   3
#define P   4
#define NWIN ((IMG - K + 1) * (IMG - K + 1))

static uint8_t image[IMG][IMG];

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
    uint8_t strip[8];
    uint8_t win[16];
    int c, i, n;
    unsigned long t0, t1, t_feed, t_get;
    unsigned lbusy, lidle, lfull, mbusy, midle, lputs, mwins;

    fill_image();

    piccolo_printf("E4a: cfg (pack-in-loop)\n");
    __win_cfg(K, P, IMG);
    __win_clear_perf();

    t0 = rdcycle();
    for (c = 0; c < IMG; c++) {
        for (i = 0; i < P; i++)
            strip[i] = image[i][c];
        __win_put(strip, P);
    }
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

    __win_cfg(K, P, IMG);
    for (c = 0; c < IMG; c++) {
        for (i = 0; i < P; i++)
            strip[i] = image[i][c];
        __win_put(strip, P);
    }
    for (n = 0; n < NWIN; n++) {
        __win_get(win, 1);
        if (!win_eq(win, golden[n])) {
            piccolo_printf("win[%d] FAIL\n", n);
            piccolo_fail(3 + n);
        }
        piccolo_printf("win[%d] OK\n", n);
    }

    piccolo_printf("E4a: PASS (pack-in-loop)\n");
    piccolo_printf("cycles: feed=%d get=%d\n", (int)t_feed, (int)t_get);
    piccolo_printf("line: busy=%d idle=%d full=%d puts=%d\n",
                   (int)lbusy, (int)lidle, (int)lfull, (int)lputs);
    piccolo_printf("merge: busy=%d idle=%d wins=%d\n",
                   (int)mbusy, (int)midle, (int)mwins);
    piccolo_pass();
    return 0;
}
