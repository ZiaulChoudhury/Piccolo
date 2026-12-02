/* ARCHIVE — Experiment E1 MMIO host as of commit 7b5a885.
 * Does not build against current ISA_WIN window_intrin.h (uses MMIO macros).
 * To reproduce E1 numbers: git checkout 7b5a885 && build MMIO sim (see piccolo_experiments.md §6).
 * On HEAD, pack-in-loop ISA host is window_poc_e4a.c.
 */
/* Piccolo + real mkLine/mkMerge: 3x3 windows over a 4x4 image.
 *
 * Image: image[r][c] = (r+1)*(c+1) % 100  (same as LineBuffer host.cpp)
 * Feed:  one left→right pass of vertical strips height P=4 (paper_code schedule)
 * Expect 4 windows at top-left (0,0),(1,0),(0,1),(1,1) in RTL pack order
 *   (columns right→left, each top→bottom).
 *
 * Build: INCLUDE_ACCEL0 sim with lb_4x4_k3_p4 on the bsc path.
 * See ../window_poc/README.md
 */
#include "piccolo.h"
#include "window_intrin.h"

#define IMG 4
#define K   3
#define P   4
#define NWIN ((IMG - K + 1) * (IMG - K + 1))

static uint8_t image[IMG][IMG];

/* Golden windows in mkMerge pack order (cols c0+2,c0+1,c0). */
static const uint8_t golden[NWIN][9] = {
    /* (0,0) */ { 3, 6, 9,  2, 4, 6,  1, 2, 3 },
    /* (1,0) */ { 6, 9,12,  4, 6, 8,  2, 3, 4 },
    /* (0,1) */ { 4, 8,12,  3, 6, 9,  2, 4, 6 },
    /* (1,1) */ { 8,12,16,  6, 9,12,  4, 6, 8 },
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

/* Piccolo implements CSR cycle / mcycle; rdcycle is cycle-accurate wall time. */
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

    fill_image();

    piccolo_printf("window_poc: cfg (mkLine+mkMerge 4x4 K3 P4)\n");
    __win_cfg(K, P, IMG);

    if (WIN_CFG_K != K || WIN_CFG_P != P || WIN_CFG_W != IMG) {
        piccolo_printf("cfg FAIL k=%d p=%d w=%d\n",
                       (int)WIN_CFG_K, (int)WIN_CFG_P, (int)WIN_CFG_W);
        piccolo_fail(1);
    }

    /* Clear accel counters just before the timed feed window. */
    __win_clear_perf();

    /* One width sweep: column strips of height P (rows 0..3). */
    piccolo_printf("window_poc: feed strips\n");
    t0 = rdcycle();
    for (c = 0; c < IMG; c++) {
        for (i = 0; i < P; i++)
            strip[i] = image[i][c];
        strip[4] = 0;
        strip[5] = 0;
        __win_put(strip, 6);
    }
    t1 = rdcycle();
    t_feed = t1 - t0;

    if (WIN_CTR != (uint32_t)IMG) {
        piccolo_printf("put count FAIL ctr=%d\n", (int)WIN_CTR);
        piccolo_fail(2);
    }

    piccolo_printf("window_poc: collect windows\n");
    t0 = rdcycle();
    for (n = 0; n < NWIN; n++) {
        __win_get(win, 1);
        if (!win_eq(win, golden[n])) {
            piccolo_printf("win[%d] FAIL got=", n);
            for (i = 0; i < 9; i++)
                piccolo_printf("%d ", (int)win[i]);
            piccolo_printf("\n");
            piccolo_fail(3 + n);
        }
    }
    t1 = rdcycle();
    t_get = t1 - t0;

    piccolo_printf("window_poc: PASS wins=%d puts=%d\n",
                   (int)WIN_WCTR, (int)WIN_CTR);
    piccolo_printf("cycles: feed=%d get=%d total=%d\n",
                   (int)t_feed, (int)t_get, (int)(t_feed + t_get));
    piccolo_printf("line: busy=%d idle=%d full=%d puts=%d\n",
                   (int)WIN_LBUSY, (int)WIN_LIDLE, (int)WIN_LFULL,
                   (int)WIN_LPUTS);
    piccolo_printf("merge: busy=%d idle=%d wins=%d\n",
                   (int)WIN_MBUSY, (int)WIN_MIDLE, (int)WIN_MWINS);
    piccolo_pass();
    return 0;
}
