/* Default host alias for E5 (same as window_poc_e5.c).
 * Frozen per-exp hosts: window_poc_e{1,4a,4b,4c,5}.c and window_poc_p2.c (E3).
 */
/* Experiment E5a/E5b — D$ win.putptr vs win.start compare (pick start).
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
static packed_strip_t strips[NSTRIP] __attribute__((aligned(8)));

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

static int check_golden(void)
{
    uint8_t win[16];
    int n;
    for (n = 0; n < NWIN; n++) {
        __win_get(win, 1);
        if (!win_eq(win, golden[n])) {
            piccolo_printf("win[%d] FAIL\n", n);
            return 3 + n;
        }
    }
    return 0;
}

static void feed_putptr(void)
{
    __asm__ volatile (
        ".insn r 0x0B, 4, 0, x0, %0, x0\n\t"
        "nop\n\t"
        ".insn r 0x0B, 4, 0, x0, %1, x0\n\t"
        "nop\n\t"
        ".insn r 0x0B, 4, 0, x0, %2, x0\n\t"
        "nop\n\t"
        ".insn r 0x0B, 4, 0, x0, %3, x0\n\t"
        :
        : "r"(&strips[0]), "r"(&strips[1]),
          "r"(&strips[2]), "r"(&strips[3])
        : "memory"
    );
}

int main(void)
{
    unsigned long t0, t1, t_feed1, t_feed2;
    unsigned lidle1, midle1, lputs1, lbusy1;
    unsigned lidle2, midle2, lputs2, lbusy2;
    int rc;

    fill_image();
    preprocess_strips();

    piccolo_printf("E5a: putptr (D$ per strip)\n");
    __win_cfg(K, P, IMG);
    __win_clear_perf();
    t0 = rdcycle();
    feed_putptr();
    t1 = rdcycle();
    t_feed1 = t1 - t0;
    lbusy1 = __win_stat_sel(1);
    lidle1 = __win_stat_sel(2);
    midle1 = __win_stat_sel(5);
    lputs1 = __win_stat_sel(6);
    rc = check_golden();
    if (rc) {
        piccolo_printf("after_feed1: busy=%d idle=%d puts=%d\n",
                       (int)lbusy1, (int)lidle1, (int)lputs1);
        piccolo_fail(rc);
    }

    piccolo_printf("E5b: start (D$ stream)\n");
    __win_cfg(K, P, IMG);
    __win_clear_perf();
    t0 = rdcycle();
    __win_start(strips, NSTRIP);
    t1 = rdcycle();
    t_feed2 = t1 - t0;
    lbusy2 = __win_stat_sel(1);
    lidle2 = __win_stat_sel(2);
    midle2 = __win_stat_sel(5);
    lputs2 = __win_stat_sel(6);
    rc = check_golden();
    if (rc) {
        piccolo_printf("after_feed2: busy=%d idle=%d puts=%d\n",
                       (int)lbusy2, (int)lidle2, (int)lputs2);
        piccolo_fail(rc);
    }

    piccolo_printf("window_poc: PASS (putptr vs start)\n");
    piccolo_printf("putptr: feed=%d line busy=%d idle=%d puts=%d merge idle=%d\n",
                   (int)t_feed1, (int)lbusy1, (int)lidle1, (int)lputs1, (int)midle1);
    piccolo_printf("start:  feed=%d line busy=%d idle=%d puts=%d merge idle=%d\n",
                   (int)t_feed2, (int)lbusy2, (int)lidle2, (int)lputs2, (int)midle2);
    if (lidle2 <= lidle1)
        piccolo_printf("pick: start (lower/equal line idle)\n");
    else
        piccolo_printf("pick: putptr (lower line idle)\n");
    piccolo_pass();
    return 0;
}
