/* E8 — private strip SRAM feed with stall-safe, unpaced line/merge pipes.
 * Build with -DWIN_IMG=… -DWIN_K=… -DWIN_P=… and WINDOW_LB=lb_${IMG}x${IMG}_k${K}_p${P}
 *   E8a: 16x16  K=3 P=8
 *   E8b: 128x128 K=3 P=8
 *
 * Flow: win.cfg → win.preload (whole image, untimed) → timed win.lstart.
 * FU counters restart at lstart and freeze once the feed drains, so
 * busy+idle is the FU execution time for the whole image.
 * Golden: every ordered window sum (stat sel 9); for IMG<=32 and K=3 also
 * every window's pixels (win.get).
 */
#include "piccolo.h"
#include "window_intrin.h"

#ifndef WIN_IMG
#define WIN_IMG 16
#endif
#ifndef WIN_K
#define WIN_K 3
#endif
#ifndef WIN_P
#define WIN_P 8
#endif

#define IMG   WIN_IMG
#define K     WIN_K
#define P     WIN_P
#define NROWS (IMG - K + 1)
#define NCOLS (IMG - K + 1)
#define NWIN  (NROWS * NCOLS)
#define NBAND (IMG / P)
#define STRIP_BEATS ((P + 7) / 8)
#define NBEATS (NBAND * IMG * STRIP_BEATS)
#define REPL1 (P - K + 1)
#define REPL2 P
#define PIXEL_CHECK (IMG <= 32 && K == 3)

#define STALL_CYCLES 5000000ul

static uint8_t image[IMG][IMG];
static uint64_t beats[NBEATS] __attribute__((aligned(8)));

static inline unsigned long rdcycle(void)
{
    unsigned long c;
    __asm__ volatile ("rdcycle %0" : "=r"(c));
    return c;
}

static void fill_image(void)
{
    int r, c;
    for (r = 0; r < IMG; r++)
        for (c = 0; c < IMG; c++)
            image[r][c] = (uint8_t)(((r + 1) * (c + 1)) % 100);
}

static void preprocess_beats(void)
{
    int band, c, i, b, idx = 0;
    for (band = 0; band < NBAND; band++) {
        int r0 = band * P;
        for (c = 0; c < IMG; c++) {
            for (b = 0; b < STRIP_BEATS; b++) {
                uint64_t w = 0;
                for (i = 0; i < 8; i++) {
                    int row = r0 + b * 8 + i;
                    if (row < r0 + P)
                        w |= ((uint64_t)image[row][c]) << (8 * i);
                }
                beats[idx++] = w;
            }
        }
    }
}

/* Paper host.cpp window order: FILL (REPL1 rows per column), then STEADY
 * bands of REPL2 rows. Walks the order one window at a time. */
static int g_steady, g_i, g_j, g_r;

static void next_window(int *row0, int *col0)
{
    *row0 = g_steady ? g_i + g_r : g_r;
    *col0 = g_j;
    if (++g_r == (g_steady ? REPL2 : REPL1)) {
        g_r = 0;
        if (++g_j == NCOLS) {
            g_j = 0;
            if (!g_steady) {
                g_steady = 1;
                g_i = REPL1;
            } else {
                g_i += REPL2;
            }
        }
    }
}

static uint32_t pop_sum(int idx)
{
    unsigned long t0 = rdcycle();
    for (;;) {
        if (__win_stat_sel(10) & 1u)
            return __win_stat_sel(9);
        if (rdcycle() - t0 > STALL_CYCLES) {
            piccolo_printf("STALL: no sum[%d]\n", idx);
            piccolo_fail(10);
        }
    }
}

static int check_golden(void)
{
    int n, row0, col0, r, c, fails = 0;
    for (n = 0; n < NWIN; n++) {
        uint32_t exp = 0, got;
        next_window(&row0, &col0);
        for (r = 0; r < K; r++)
            for (c = 0; c < K; c++)
                exp += image[row0 + r][col0 + c];
        got = pop_sum(n);
        if (got != exp) {
            if (fails < 8)
                piccolo_printf("sum[%d] FAIL got=%d exp=%d\n", n, (int)got, (int)exp);
            fails++;
        }
#if PIXEL_CHECK
        {
            uint8_t win[16];
            int k = 0, bad = 0;
            __win_get(win, 1);
            for (c = K - 1; c >= 0; c--)
                for (r = 0; r < K; r++)
                    if (win[k++] != image[row0 + r][col0 + c])
                        bad = 1;
            if (bad) {
                if (fails < 8)
                    piccolo_printf("win[%d] pixel FAIL\n", n);
                fails++;
            }
        }
#endif
    }
    return fails;
}

int main(void)
{
    unsigned long t0, t1;
    unsigned lbusy, lidle, lputs, mbusy, midle, mwins;
    int fails;

    fill_image();
    preprocess_beats();

    piccolo_printf("E8: %dx%d K=%d P=%d beats=%d windows=%d\n",
                   IMG, IMG, K, P, NBEATS, NWIN);

    __win_cfg(K, P, IMG);
    __win_preload(beats, NBEATS);
    t0 = rdcycle();
    __win_lstart(NBEATS);
    t1 = rdcycle();
    if (!__win_wait_frozen(1000000ul)) {
        piccolo_printf("E8: counters never froze\n");
        piccolo_fail(11);
    }

    lbusy = __win_stat_sel(1);
    lidle = __win_stat_sel(2);
    lputs = __win_stat_sel(6);
    mbusy = __win_stat_sel(4);
    midle = __win_stat_sel(5);
    mwins = __win_stat_sel(7);

    piccolo_printf("E8: host lstart cy=%d puts=%d/%d merge beats=%d\n",
                   (int)(t1 - t0), (int)lputs, NBEATS, (int)mwins);
    piccolo_printf("E8: mkLine  busy=%d idle=%d exec=%d\n",
                   (int)lbusy, (int)lidle, (int)(lbusy + lidle));
    piccolo_printf("E8: mkMerge busy=%d idle=%d exec=%d\n",
                   (int)mbusy, (int)midle, (int)(mbusy + midle));

    fails = check_golden();
    if (fails) {
        piccolo_printf("window_poc_e8: GOLDEN FAIL fails=%d/%d\n", fails, NWIN);
        piccolo_fail(fails < 200 ? fails : 200);
    }
    piccolo_printf("window_poc_e8: GOLDEN PASS %d/%d windows%s\n",
                   NWIN, NWIN, PIXEL_CHECK ? " (sums + pixels)" : " (sums)");
    piccolo_pass();
    return 0;
}
