/* Generalized 3x3 kernel pilot: SW-Naive vs SW-Opt vs WB-Scalar drain.
 *
 *   piccolo-clang -O3 -DWIN_IMG=16|128 -DWIN_K=3 -DWIN_P=8 \
 *       examples/window_poc_gen_kernels.c -o /tmp/gen_kernels.elf
 *
 * RTL: WINDOW_LB=lb_${IMG}x${IMG}_k3_p8 LPACE=0 WIN_DRAIN_MODE=scalar
 *
 * win.get layout (3x 32-bit words, little-endian bytes) matches
 * window_poc_drain.c: columns right→left, each top→bottom:
 *   w0: p02,p12,p22,p01   w1: p11,p21,p00,p10   w2: p20
 * Strip pack: band-major, per column, P pixels packed into 64-bit beats
 * (8 pixels/beat, STRIP_BEATS=(P+7)/8), same as preprocess_beats_into().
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

#if IMG >= 128
#define FROZEN_MAX_CYC 25000000ul
#else
#define FROZEN_MAX_CYC 2000000ul
#endif

static uint8_t image[IMG][IMG];
static uint64_t beats[NBEATS] __attribute__((aligned(8)));
static uint8_t out_naive[NROWS][NCOLS];
static uint8_t out_opt[NROWS][NCOLS];
static uint8_t out_wb[NROWS][NCOLS];
static uint8_t dcache_scrub[65536] __attribute__((aligned(64)));

static inline unsigned long rdcycle(void)
{
    unsigned long c;
    __asm__ volatile ("rdcycle %0" : "=r"(c) :: "memory");
    return c;
}

static inline unsigned long rdinstret(void)
{
    unsigned long n;
    __asm__ volatile ("rdinstret %0" : "=r"(n) :: "memory");
    return n;
}

static void fill_image(void)
{
    int r, c;
    for (r = 0; r < IMG; r++)
        for (c = 0; c < IMG; c++)
            image[r][c] = (uint8_t)(((r + 1) * (c + 1)) % 100);
}

static void flush_dcache_cold(void)
{
    volatile uint32_t sink = 0;
    unsigned i;
    for (i = 0; i < sizeof(dcache_scrub); i += 64)
        sink ^= *(volatile uint32_t *)&dcache_scrub[i];
    (void)sink;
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

static int wait_complete(void)
{
    unsigned long t0 = rdcycle();
    for (;;) {
        if (__win_stream_complete())
            return 1;
        if (rdcycle() - t0 > FROZEN_MAX_CYC)
            return 0;
    }
}

static int cmp_out(const uint8_t a[NROWS][NCOLS], const uint8_t b[NROWS][NCOLS],
                   const char *tag)
{
    int r, c;
    for (r = 0; r < NROWS; r++) {
        for (c = 0; c < NCOLS; c++) {
            if (a[r][c] != b[r][c]) {
                piccolo_printf("MISMATCH %s r=%d c=%d naive=%d other=%d\n",
                               tag, r, c, (int)a[r][c], (int)b[r][c]);
                return 1;
            }
        }
    }
    return 0;
}

static inline int iabs(int x) { return x < 0 ? -x : x; }

static inline uint8_t k_sobel(uint8_t p00, uint8_t p01, uint8_t p02,
                              uint8_t p10, uint8_t p11, uint8_t p12,
                              uint8_t p20, uint8_t p21, uint8_t p22)
{
    int gx = -(int)p00 + (int)p02 - 2 * (int)p10 + 2 * (int)p12
             - (int)p20 + (int)p22;
    int gy = -(int)p00 - 2 * (int)p01 - (int)p02
             + (int)p20 + 2 * (int)p21 + (int)p22;
    int mag = iabs(gx) + iabs(gy);
    (void)p11;
    if (mag > 255)
        mag = 255;
    return (uint8_t)mag;
}

/* Clockwise from NW vs center; bit=1 iff neighbor >= center. */
static inline uint8_t k_census(uint8_t p00, uint8_t p01, uint8_t p02,
                               uint8_t p10, uint8_t p11, uint8_t p12,
                               uint8_t p20, uint8_t p21, uint8_t p22)
{
    uint8_t m = 0;
    if (p00 >= p11) m |= 1u;
    if (p01 >= p11) m |= 2u;
    if (p02 >= p11) m |= 4u;
    if (p12 >= p11) m |= 8u;
    if (p22 >= p11) m |= 16u;
    if (p21 >= p11) m |= 32u;
    if (p20 >= p11) m |= 64u;
    if (p10 >= p11) m |= 128u;
    return m;
}

static inline uint8_t k_erode(uint8_t p00, uint8_t p01, uint8_t p02,
                              uint8_t p10, uint8_t p11, uint8_t p12,
                              uint8_t p20, uint8_t p21, uint8_t p22)
{
    uint8_t m = p00;
    if (p01 < m) m = p01;
    if (p02 < m) m = p02;
    if (p10 < m) m = p10;
    if (p11 < m) m = p11;
    if (p12 < m) m = p12;
    if (p20 < m) m = p20;
    if (p21 < m) m = p21;
    if (p22 < m) m = p22;
    return m;
}

#define NAIVE_LOOP(OUT, FN)                                                      \
    do {                                                                         \
        int r, c;                                                                \
        for (r = 0; r < NROWS; r++) {                                            \
            for (c = 0; c < NCOLS; c++) {                                        \
                (OUT)[r][c] = FN(image[r][c], image[r][c + 1], image[r][c + 2],  \
                                 image[r + 1][c], image[r + 1][c + 1],           \
                                 image[r + 1][c + 2], image[r + 2][c],           \
                                 image[r + 2][c + 1], image[r + 2][c + 2]);      \
            }                                                                    \
        }                                                                        \
    } while (0)

#define OPT_LOOP(OUT, FN)                                                        \
    do {                                                                         \
        int r, c;                                                                \
        for (r = 0; r < NROWS; r++) {                                            \
            uint8_t a0 = image[r][0], a1 = image[r + 1][0], a2 = image[r + 2][0];\
            uint8_t b0 = image[r][1], b1 = image[r + 1][1], b2 = image[r + 2][1];\
            uint8_t c0 = image[r][2], c1 = image[r + 1][2], c2 = image[r + 2][2];\
            (OUT)[r][0] = FN(a0, b0, c0, a1, b1, c1, a2, b2, c2);                \
            for (c = 1; c < NCOLS; c++) {                                        \
                a0 = b0; a1 = b1; a2 = b2;                                       \
                b0 = c0; b1 = c1; b2 = c2;                                       \
                c0 = image[r][c + 2];                                            \
                c1 = image[r + 1][c + 2];                                        \
                c2 = image[r + 2][c + 2];                                        \
                (OUT)[r][c] = FN(a0, b0, c0, a1, b1, c1, a2, b2, c2);            \
            }                                                                    \
        }                                                                        \
    } while (0)

#define WB_LOOP(OUT, FN)                                                         \
    do {                                                                         \
        int steady = 0, i = 0, j = 0, rr = 0, n;                                 \
        for (n = 0; n < NWIN; n++) {                                             \
            int row0 = steady ? i + rr : rr;                                     \
            int col0 = j;                                                        \
            uint32_t w0, w1, w2;                                                 \
            uint8_t p02, p12, p22, p01, p11, p21, p00, p10, p20;                 \
            __asm__ volatile (".insn r 0x0B, 2, 0, %0, x0, x0" : "=r"(w0));      \
            __asm__ volatile (".insn r 0x0B, 2, 0, %0, x0, x0" : "=r"(w1));      \
            __asm__ volatile (".insn r 0x0B, 2, 0, %0, x0, x0" : "=r"(w2));      \
            p02 = (uint8_t)w0;                                                   \
            p12 = (uint8_t)(w0 >> 8);                                            \
            p22 = (uint8_t)(w0 >> 16);                                           \
            p01 = (uint8_t)(w0 >> 24);                                           \
            p11 = (uint8_t)w1;                                                   \
            p21 = (uint8_t)(w1 >> 8);                                            \
            p00 = (uint8_t)(w1 >> 16);                                           \
            p10 = (uint8_t)(w1 >> 24);                                           \
            p20 = (uint8_t)w2;                                                   \
            (OUT)[row0][col0] = FN(p00, p01, p02, p10, p11, p12, p20, p21, p22); \
            if (++rr == (steady ? REPL2 : REPL1)) {                              \
                rr = 0;                                                          \
                if (++j == NCOLS) {                                              \
                    j = 0;                                                       \
                    if (!steady) {                                               \
                        steady = 1;                                              \
                        i = REPL1;                                               \
                    } else {                                                     \
                        i += REPL2;                                              \
                    }                                                            \
                }                                                                \
            }                                                                    \
        }                                                                        \
    } while (0)

static void report_timing(const char *kern, const char *impl,
                          unsigned long cyc, unsigned long inst)
{
    unsigned cpi_m = inst ? (unsigned)((cyc * 1000ul) / inst) : 0;
    unsigned cyc_win = (unsigned)(cyc / (unsigned long)NWIN);
    piccolo_printf("KERN %s impl %s cyc=%u instret=%u cpi_milli=%u cyc_win=%u\n",
                   kern, impl, (unsigned)cyc, (unsigned)inst, cpi_m, cyc_win);
}

static void report_stat(const char *kern)
{
    unsigned lbusy = __win_stat_sel(1);
    unsigned lidle = __win_stat_sel(2);
    unsigned lfull = __win_stat_sel(3);
    unsigned mbusy = __win_stat_sel(4);
    unsigned midle = __win_stat_sel(5);
    unsigned mwins = __win_stat_sel(7);
    unsigned wcnt  = __win_stat_sel(10) >> 8;
    piccolo_printf("KERN %s stat lbusy=%u lidle=%u lfull=%u mbusy=%u midle=%u "
                   "mwins=%u win_count=%u\n",
                   kern, lbusy, lidle, lfull, mbusy, midle, mwins, wcnt);
}

static int run_kernel(const char *kern,
                      void (*naive_fn)(void),
                      void (*opt_fn)(void),
                      void (*wb_fn)(void))
{
    unsigned long t0, t1, i0, i1;

    flush_dcache_cold();
    t0 = rdcycle(); i0 = rdinstret();
    naive_fn();
    t1 = rdcycle(); i1 = rdinstret();
    report_timing(kern, "naive", t1 - t0, i1 - i0);

    flush_dcache_cold();
    t0 = rdcycle(); i0 = rdinstret();
    opt_fn();
    t1 = rdcycle(); i1 = rdinstret();
    report_timing(kern, "opt", t1 - t0, i1 - i0);
    if (cmp_out(out_naive, out_opt, kern)) {
        piccolo_printf("KERN %s verify FAIL opt\n", kern);
        return 1;
    }

    flush_dcache_cold();
    t0 = rdcycle(); i0 = rdinstret();
    preprocess_beats();
    t1 = rdcycle(); i1 = rdinstret();
    report_timing(kern, "pack", t1 - t0, i1 - i0);

    __win_cfg(K, P, IMG);
    __win_clear_perf();
    preprocess_beats();
    flush_dcache_cold();
    t0 = rdcycle(); i0 = rdinstret();
    __win_start(beats, NBEATS);
    wb_fn();
    t1 = rdcycle(); i1 = rdinstret();
    report_timing(kern, "wb_drain", t1 - t0, i1 - i0);
    if (!wait_complete()) {
        piccolo_printf("KERN %s COMPLETE_FAIL drain\n", kern);
        return 1;
    }
    report_stat(kern);
    if (cmp_out(out_naive, out_wb, kern)) {
        piccolo_printf("KERN %s verify FAIL wb_drain\n", kern);
        return 1;
    }

    __win_cfg(K, P, IMG);
    __win_clear_perf();
    flush_dcache_cold();
    t0 = rdcycle(); i0 = rdinstret();
    preprocess_beats();
    __win_start(beats, NBEATS);
    wb_fn();
    t1 = rdcycle(); i1 = rdinstret();
    report_timing(kern, "wb_e2e", t1 - t0, i1 - i0);
    if (!wait_complete()) {
        piccolo_printf("KERN %s COMPLETE_FAIL e2e\n", kern);
        return 1;
    }
    if (cmp_out(out_naive, out_wb, kern)) {
        piccolo_printf("KERN %s verify FAIL wb_e2e\n", kern);
        return 1;
    }

    piccolo_printf("KERN %s verify PASS\n", kern);
    return 0;
}

static void naive_sobel(void) { NAIVE_LOOP(out_naive, k_sobel); }
static void opt_sobel(void)   { OPT_LOOP(out_opt, k_sobel); }
static void wb_sobel(void)    { WB_LOOP(out_wb, k_sobel); }

static void naive_census(void) { NAIVE_LOOP(out_naive, k_census); }
static void opt_census(void)   { OPT_LOOP(out_opt, k_census); }
static void wb_census(void)    { WB_LOOP(out_wb, k_census); }

static void naive_erode(void) { NAIVE_LOOP(out_naive, k_erode); }
static void opt_erode(void)   { OPT_LOOP(out_opt, k_erode); }
static void wb_erode(void)    { WB_LOOP(out_wb, k_erode); }

int main(void)
{
    int fails = 0;

    fill_image();
    piccolo_printf("GENK_BEGIN img=%d k=%d p=%d nwin=%d nbeats=%d scalar -O3\n",
                   IMG, K, P, NWIN, NBEATS);

    fails += run_kernel("sobel",  naive_sobel,  opt_sobel,  wb_sobel);
    fails += run_kernel("census", naive_census, opt_census, wb_census);
    fails += run_kernel("erode",  naive_erode,  opt_erode,  wb_erode);

    if (fails) {
        piccolo_printf("window_poc_gen_kernels: FAIL fails=%d\n", fails);
        piccolo_fail(fails);
    }
    piccolo_printf("window_poc_gen_kernels: PASS img=%d nwin=%d\n", IMG, NWIN);
    piccolo_pass();
    return 0;
}
