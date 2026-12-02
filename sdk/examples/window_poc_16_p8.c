/* E6 — 16x16 image, K=3, P=8; win.start feed; measure FU idle.
 * Build sim: WINDOW_LB=lb_16x16_k3_p8
 *
 * Schedule: two height-P bands (rows 0..7 then 8..15), 16 column strips each
 * → 32 packed 8B strips (MEMIN=64). Windows: 14x14 = 196.
 */
#include "piccolo.h"
#include "window_intrin.h"

#define IMG   16
#define K     3
#define P     8
#define NWIN  ((IMG - K + 1) * (IMG - K + 1))
#define NBAND (IMG / P)
#define NSTRIP (NBAND * IMG)

typedef struct {
    uint32_t lo;
    uint32_t hi;
} packed_strip_t;

static uint8_t image[IMG][IMG];
static packed_strip_t strips[NSTRIP] __attribute__((aligned(8)));
static uint8_t golden[NWIN][9];

static void fill_image(void)
{
    int r, c;
    for (r = 0; r < IMG; r++)
        for (c = 0; c < IMG; c++)
            image[r][c] = (uint8_t)(((r + 1) * (c + 1)) % 100);
}

/* Pixel pack: columns right→left, top→bottom.
 * Emit order: merge get_0/get_1 = two row origins per column, then next col;
 * row-pairs advance by 2 (matches 4x4: (0,0),(1,0),(0,1),(1,1),…).
 */
static void build_golden(void)
{
    int wr0, wr, wc, n, col, row, k;
    int nrows = IMG - K + 1;
    int ncols = IMG - K + 1;
    n = 0;
    for (wr0 = 0; wr0 < nrows; wr0 += 2) {
        for (wc = 0; wc < ncols; wc++) {
            for (wr = wr0; wr < wr0 + 2 && wr < nrows; wr++) {
                k = 0;
                for (col = K - 1; col >= 0; col--)
                    for (row = 0; row < K; row++)
                        golden[n][k++] = image[wr + row][wc + col];
                n++;
            }
        }
    }
}

static void preprocess_strips(void)
{
    int band, c, i, idx;
    idx = 0;
    for (band = 0; band < NBAND; band++) {
        int r0 = band * P;
        for (c = 0; c < IMG; c++) {
            uint32_t lo = 0, hi = 0;
            for (i = 0; i < 4; i++)
                lo |= ((uint32_t)image[r0 + i][c]) << (8 * i);
            for (i = 4; i < P; i++)
                hi |= ((uint32_t)image[r0 + i][c]) << (8 * (i - 4));
            strips[idx].lo = lo;
            strips[idx].hi = hi;
            idx++;
        }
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

static int check_golden(void)
{
    uint8_t win[16];
    int n;
    for (n = 0; n < NWIN; n++) {
        __win_get(win, 1);
        if (!win_eq(win, golden[n])) {
            piccolo_printf("win[%d] FAIL\n", n);
            return 3 + (n < 200 ? n : 200);
        }
    }
    return 0;
}

int main(void)
{
    unsigned long t0, t1, t_feed;
    unsigned lbusy, lidle, lfull, lputs, mbusy, midle, mwins;
    int rc;

    fill_image();
    build_golden();
    preprocess_strips();

    piccolo_printf("E6: 16x16 K=3 P=8 win.start NSTRIP=%d NWIN=%d\n",
                   NSTRIP, NWIN);
    __win_cfg(K, P, IMG);
    __win_clear_perf();

    t0 = rdcycle();
    __win_start(strips, NSTRIP);
    t1 = rdcycle();
    t_feed = t1 - t0;

    lbusy = __win_stat_sel(1);
    lidle = __win_stat_sel(2);
    lfull = __win_stat_sel(3);
    mbusy = __win_stat_sel(4);
    midle = __win_stat_sel(5);
    lputs = __win_stat_sel(6);
    mwins = __win_stat_sel(7);

    piccolo_printf("after_feed: feed=%d line busy=%d idle=%d full=%d puts=%d\n",
                   (int)t_feed, (int)lbusy, (int)lidle, (int)lfull, (int)lputs);
    piccolo_printf("after_feed: merge busy=%d idle=%d wins=%d\n",
                   (int)mbusy, (int)midle, (int)mwins);

    piccolo_printf("E6: feed=%d line busy=%d idle=%d full=%d puts=%d merge idle=%d wins=%d\n",
                   (int)t_feed, (int)lbusy, (int)lidle, (int)lfull,
                   (int)lputs, (int)midle, (int)mwins);

    rc = check_golden();
    if (rc) {
        piccolo_printf("window_poc_16_p8: IDLE_OK golden FAIL rc=%d\n", rc);
        /* Idle snapshot above is still valid; golden order/schedule TBD for 16x16. */
        piccolo_fail(rc);
    }

    piccolo_printf("window_poc_16_p8: PASS\n");
    piccolo_pass();
    return 0;
}
