/* Piccolo window POC #2: P=2 parallel feed over 4x4, K=3.
 *
 * Host feeds 2 elements per PUT (parallelism P=2).
 * FILL:  column strips of rows 0..1 across width
 * STEADY: column strips of rows 2..3 across width
 * Each merge beat yields 2 parallel 3x3 windows (get_0, get_1).
 * Total: 4 windows over the 4x4 image (2x2 top-left positions).
 *
 * Requires sim built with WINDOW_LB=lb_4x4_k3_p2 (see window_poc/README.md).
 */
#include "piccolo.h"
#include "window_intrin.h"

#define IMG 4
#define K   3
#define P   2
#define NWIN ((IMG - K + 1) * (IMG - K + 1))

static uint8_t image[IMG][IMG];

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

static inline unsigned long rdcycle(void)
{
    unsigned long c;
    __asm__ volatile ("rdcycle %0" : "=r"(c));
    return c;
}

static void put_strip(int r0)
{
    uint8_t strip[4];
    int c, i;
    for (c = 0; c < IMG; c++) {
        for (i = 0; i < P; i++)
            strip[i] = image[r0 + i][c];
        strip[2] = 0;
        strip[3] = 0;
        __win_put(strip, P);
    }
}

int main(void)
{
    uint8_t win[16];
    int n, i;
    unsigned long t0, t1;

    fill_image();

    piccolo_printf("window_poc_p2: cfg (mkLine+mkMerge 4x4 K3 P2)\n");
    __win_cfg(K, P, IMG);

    if (WIN_CFG_K != K || WIN_CFG_P != P || WIN_CFG_W != IMG) {
        piccolo_printf("cfg FAIL k=%d p=%d w=%d\n",
                       (int)WIN_CFG_K, (int)WIN_CFG_P, (int)WIN_CFG_W);
        piccolo_fail(1);
    }

    __win_clear_perf();
    t0 = rdcycle();

    /* FILL: 2-tall strips for rows 0..1 */
    piccolo_printf("window_poc_p2: FILL rows 0..1\n");
    put_strip(0);

    /* STEADY: 2-tall strips for rows 2..3 — produces 2 windows per column group */
    piccolo_printf("window_poc_p2: STEADY rows 2..3\n");
    put_strip(2);

    t1 = rdcycle();
    piccolo_printf("cycles: feed=%d\n", (int)(t1 - t0));

    if (WIN_CTR != (uint32_t)(2 * IMG)) {
        piccolo_printf("put count FAIL ctr=%d expect=%d\n",
                       (int)WIN_CTR, 2 * IMG);
        piccolo_fail(2);
    }

    piccolo_printf("window_poc_p2: collect %d windows (2 parallel / beat)\n", NWIN);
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
        piccolo_printf("win[%d] OK\n", n);
    }
    t1 = rdcycle();

    piccolo_printf("window_poc_p2: PASS wins=%d puts=%d\n",
                   (int)WIN_WCTR, (int)WIN_CTR);
    piccolo_printf("cycles: get=%d\n", (int)(t1 - t0));
    piccolo_printf("line: busy=%d idle=%d full=%d puts=%d\n",
                   (int)WIN_LBUSY, (int)WIN_LIDLE, (int)WIN_LFULL,
                   (int)WIN_LPUTS);
    piccolo_printf("merge: busy=%d idle=%d wins=%d\n",
                   (int)WIN_MBUSY, (int)WIN_MIDLE, (int)WIN_MWINS);
    piccolo_pass();
    return 0;
}
