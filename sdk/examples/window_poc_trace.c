/* 4x4 K=3 P=4 — private strip SRAM efficiency vs D$ win.start.
 * Protocol: cfg → preload → clear_perf → timed lstart → eff%.
 */
#include "piccolo.h"
#include "window_intrin.h"

#define IMG 4
#define K 3
#define P 4
#define NSTRIP IMG
#define NWIN ((IMG - K + 1) * (IMG - K + 1))

typedef struct { unsigned lo, hi; } packed_strip_t;

static uint8_t image[IMG][IMG];
static packed_strip_t strips[NSTRIP] __attribute__((aligned(8)));

static void fill_image(void)
{
    int r, c, v = 1;
    for (r = 0; r < IMG; r++)
        for (c = 0; c < IMG; c++)
            image[r][c] = (uint8_t)(v++);
}

static void preprocess_strips(void)
{
    int c, r;
    for (c = 0; c < NSTRIP; c++) {
        unsigned lo = 0, hi = 0;
        for (r = 0; r < IMG; r++) {
            unsigned b = image[r][c];
            if (r < 4)
                lo |= b << (8 * r);
            else
                hi |= b << (8 * (r - 4));
        }
        strips[c].lo = lo;
        strips[c].hi = hi;
    }
}

static inline unsigned long rdcycle(void)
{
    unsigned long c;
    __asm__ volatile ("rdcycle %0" : "=r"(c));
    return c;
}

static void print_eff(const char *tag, unsigned long feed,
                      unsigned lbusy, unsigned lidle, unsigned lputs)
{
    unsigned N = lbusy + lidle;
    unsigned eff_x10 = N ? (NWIN * 1000) / (N * (unsigned)P) : 0;
    piccolo_printf("%s: feed=%d puts=%d line busy=%d idle=%d N=%d\n",
                   tag, (int)feed, (int)lputs, (int)lbusy, (int)lidle, (int)N);
    piccolo_printf("%s: eff M=%d N=%d P=%d  (M/N)/P*100 = %d.%d%%\n",
                   tag, NWIN, (int)N, P, (int)(eff_x10 / 10), (int)(eff_x10 % 10));
}

int main(void)
{
    unsigned long t0, t1;
    unsigned lbusy, lidle, lputs;

    fill_image();
    preprocess_strips();

    /* --- Baseline: D$ win.start --- */
    __win_cfg(K, P, IMG);
    __win_clear_perf();
    t0 = rdcycle();
    __win_start(strips, NSTRIP);
    t1 = rdcycle();
    lbusy = __win_stat_sel(1);
    lidle = __win_stat_sel(2);
    lputs = __win_stat_sel(6);
    print_eff("dstart", t1 - t0, lbusy, lidle, lputs);

    /* --- Private SRAM: preload (untimed) then lstart (timed) --- */
    __win_cfg(K, P, IMG);
    __win_preload(strips, NSTRIP);
    __win_clear_perf();
    t0 = rdcycle();
    __win_lstart(NSTRIP);
    t1 = rdcycle();
    lbusy = __win_stat_sel(1);
    lidle = __win_stat_sel(2);
    lputs = __win_stat_sel(6);
    print_eff("lstart", t1 - t0, lbusy, lidle, lputs);

    piccolo_pass();
    return 0;
}
