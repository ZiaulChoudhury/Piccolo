/* Window-Vector FU 3x3 kernel suite (6 kernels):
 *   SW-Naive vs SW-Opt vs VecFU-Mem vs WB-VecFU.
 *
 *   piccolo-clang -O3 -DWIN_IMG=16|128 -DWIN_K=3 -DWIN_P=8 \
 *       examples/window_poc_vec_kernels.c -o /tmp/vec_kernels.elf
 *
 * Same scalar-drain RTL as window_poc_gen_kernels.c.
 * VecFU-Mem feeds v0 from raster loads (9x vwin.set); no pack, win.*, or vwin.load.
 */
#include "piccolo.h"
#include "window_intrin.h"
#include "window_vec_intrin.h"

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
static uint8_t out_mem[NROWS][NCOLS];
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

static unsigned checksum_out(const uint8_t a[NROWS][NCOLS])
{
    unsigned s = 0;
    int r, c;
    for (r = 0; r < NROWS; r++)
        for (c = 0; c < NCOLS; c++)
            s += a[r][c];
    return s;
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

static inline uint8_t k_gauss(uint8_t p00, uint8_t p01, uint8_t p02,
                              uint8_t p10, uint8_t p11, uint8_t p12,
                              uint8_t p20, uint8_t p21, uint8_t p22)
{
    int s = (int)p00 + 2 * (int)p01 + (int)p02
          + 2 * (int)p10 + 4 * (int)p11 + 2 * (int)p12
          + (int)p20 + 2 * (int)p21 + (int)p22;
    return (uint8_t)(s >> 4);
}

/* Branchless 19-node compare-swap; median lands in p[4]. */
#define CSWAP9(A, I, J)                                                        \
    do {                                                                       \
        int _a = (A)[I], _b = (A)[J];                                          \
        int _lo = (_a < _b) ? _a : _b;                                         \
        int _hi = (_a < _b) ? _b : _a;                                         \
        (A)[I] = _lo;                                                          \
        (A)[J] = _hi;                                                          \
    } while (0)

static inline int med9(int p0, int p1, int p2, int p3, int p4,
                       int p5, int p6, int p7, int p8)
{
    int p[9];
    p[0] = p0; p[1] = p1; p[2] = p2;
    p[3] = p3; p[4] = p4; p[5] = p5;
    p[6] = p6; p[7] = p7; p[8] = p8;
    CSWAP9(p, 1, 2); CSWAP9(p, 4, 5); CSWAP9(p, 7, 8);
    CSWAP9(p, 0, 1); CSWAP9(p, 3, 4); CSWAP9(p, 6, 7);
    CSWAP9(p, 1, 2); CSWAP9(p, 4, 5); CSWAP9(p, 7, 8);
    CSWAP9(p, 0, 3); CSWAP9(p, 5, 8); CSWAP9(p, 4, 7);
    CSWAP9(p, 3, 6); CSWAP9(p, 1, 4); CSWAP9(p, 2, 5);
    CSWAP9(p, 4, 7); CSWAP9(p, 4, 2); CSWAP9(p, 6, 4);
    CSWAP9(p, 4, 2);
    return p[4];
}

static inline uint8_t k_median(uint8_t p00, uint8_t p01, uint8_t p02,
                               uint8_t p10, uint8_t p11, uint8_t p12,
                               uint8_t p20, uint8_t p21, uint8_t p22)
{
    return (uint8_t)med9((int)p00, (int)p01, (int)p02,
                         (int)p10, (int)p11, (int)p12,
                         (int)p20, (int)p21, (int)p22);
}

/* Integer gradient-guided Canny NMS. Buckets: tan(22.5°) ≈ 5/12. */
static inline uint8_t k_canny_nms(uint8_t p00, uint8_t p01, uint8_t p02,
                                  uint8_t p10, uint8_t p11, uint8_t p12,
                                  uint8_t p20, uint8_t p21, uint8_t p22)
{
    int gx = -(int)p00 + (int)p02 - 2 * (int)p10 + 2 * (int)p12
             - (int)p20 + (int)p22;
    int gy = -(int)p00 - 2 * (int)p01 - (int)p02
             + (int)p20 + 2 * (int)p21 + (int)p22;
    int ax = iabs(gx), ay = iabs(gy);
    int mag = ax + ay;
    uint8_t n1, n2;
    if (mag > 255)
        mag = 255;
    if (12 * ay < 5 * ax) {
        n1 = p10;
        n2 = p12;
    } else if (12 * ax < 5 * ay) {
        n1 = p01;
        n2 = p21;
    } else if ((gx ^ gy) >= 0) {
        n1 = p00;
        n2 = p22;
    } else {
        n1 = p02;
        n2 = p20;
    }
    if (p11 >= n1 && p11 >= n2)
        return (uint8_t)mag;
    return 0;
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

/* Memory-fed Vector FU: 9 raster loads into v0, then the same compute as WB-Vec. */
static inline void mem_load_v0(int r, int c)
{
    __vwin_set(0, 0, image[r][c]);
    __vwin_set(0, 1, image[r][c + 1]);
    __vwin_set(0, 2, image[r][c + 2]);
    __vwin_set(0, 3, image[r + 1][c]);
    __vwin_set(0, 4, image[r + 1][c + 1]);
    __vwin_set(0, 5, image[r + 1][c + 2]);
    __vwin_set(0, 6, image[r + 2][c]);
    __vwin_set(0, 7, image[r + 2][c + 1]);
    __vwin_set(0, 8, image[r + 2][c + 2]);
}

#define MEM_LOOP(OUT, KERN_EXPR)                                                 \
    do {                                                                         \
        int r, c;                                                                \
        for (r = 0; r < NROWS; r++) {                                            \
            for (c = 0; c < NCOLS; c++) {                                        \
                mem_load_v0(r, c);                                               \
                (OUT)[r][c] = (KERN_EXPR);                                       \
            }                                                                    \
        }                                                                        \
    } while (0)

/* Hardware window order: FILL columns × REPL1 rows, then STEADY bands × REPL2. */
#define VEC_STRIP_LOOP(OUT, KERN_EXPR)                                           \
    do {                                                                         \
        int c, r, base;                                                          \
        for (c = 0; c < NCOLS; c++)                                              \
            for (r = 0; r < REPL1; r++)                                          \
                (OUT)[r][c] = (KERN_EXPR);                                       \
        for (base = REPL1; base < NROWS; base += REPL2)                          \
            for (c = 0; c < NCOLS; c++)                                          \
                for (r = 0; r < REPL2 && (base + r) < NROWS; r++)                \
                    (OUT)[base + r][c] = (KERN_EXPR);                            \
    } while (0)

static void load_sobel_weights(void)
{
    /* v1 = Gx, v2 = Gy; row-major lanes. */
    __vwin_set(1, 0, -1); __vwin_set(1, 1, 0);  __vwin_set(1, 2, 1);
    __vwin_set(1, 3, -2); __vwin_set(1, 4, 0);  __vwin_set(1, 5, 2);
    __vwin_set(1, 6, -1); __vwin_set(1, 7, 0);  __vwin_set(1, 8, 1);
    __vwin_set(2, 0, -1); __vwin_set(2, 1, -2); __vwin_set(2, 2, -1);
    __vwin_set(2, 3, 0);  __vwin_set(2, 4, 0);  __vwin_set(2, 5, 0);
    __vwin_set(2, 6, 1);  __vwin_set(2, 7, 2);  __vwin_set(2, 8, 1);
}

static void load_gauss_weights(void)
{
    /* v3 = [1,2,1; 2,4,2; 1,2,1]; row-major lanes. */
    __vwin_set(3, 0, 1); __vwin_set(3, 1, 2); __vwin_set(3, 2, 1);
    __vwin_set(3, 3, 2); __vwin_set(3, 4, 4); __vwin_set(3, 5, 2);
    __vwin_set(3, 6, 1); __vwin_set(3, 7, 2); __vwin_set(3, 8, 1);
}

static uint8_t compute_sobel(void)
{
    int gx, gy, mag;
    gx = __vwin_dot(0, 1);
    gy = __vwin_dot(0, 2);
    mag = iabs(gx) + iabs(gy);
    if (mag > 255)
        mag = 255;
    return (uint8_t)mag;
}

static uint8_t compute_census(void)
{
    return (uint8_t)__vwin_cmp(0, 4);
}

static uint8_t compute_erode(void)
{
    return (uint8_t)__vwin_red(0, VWIN_RED_MIN);
}

static uint8_t compute_gauss(void)
{
    int s = __vwin_dot(0, 3);
    return (uint8_t)(s >> 4);
}

static uint8_t compute_median(void)
{
    return (uint8_t)__vwin_red_med(0);
}

static uint8_t compute_canny_nms(void)
{
    int gx, gy, ax, ay, mag, p11, n1, n2;
    gx = __vwin_dot(0, 1);
    gy = __vwin_dot(0, 2);
    p11 = __vwin_getlane(0, 4);
    ax = iabs(gx);
    ay = iabs(gy);
    mag = ax + ay;
    if (mag > 255)
        mag = 255;
    if (12 * ay < 5 * ax) {
        n1 = __vwin_getlane(0, 3); /* p10 */
        n2 = __vwin_getlane(0, 5); /* p12 */
    } else if (12 * ax < 5 * ay) {
        n1 = __vwin_getlane(0, 1); /* p01 */
        n2 = __vwin_getlane(0, 7); /* p21 */
    } else if ((gx ^ gy) >= 0) {
        n1 = __vwin_getlane(0, 0); /* p00 */
        n2 = __vwin_getlane(0, 8); /* p22 */
    } else {
        n1 = __vwin_getlane(0, 2); /* p02 */
        n2 = __vwin_getlane(0, 6); /* p20 */
    }
    if (p11 >= n1 && p11 >= n2)
        return (uint8_t)mag;
    return 0;
}

static uint8_t vec_sobel(void)  { __vwin_load(0); return compute_sobel(); }
static uint8_t vec_census(void) { __vwin_load(0); return compute_census(); }
static uint8_t vec_erode(void)  { __vwin_load(0); return compute_erode(); }
static uint8_t vec_gauss(void)  { __vwin_load(0); return compute_gauss(); }
static uint8_t vec_median(void) { __vwin_load(0); return compute_median(); }
static uint8_t vec_canny_nms(void) { __vwin_load(0); return compute_canny_nms(); }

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

static void naive_sobel(void)  { NAIVE_LOOP(out_naive, k_sobel); }
static void opt_sobel(void)    { OPT_LOOP(out_opt, k_sobel); }
static void mem_sobel(void)    { MEM_LOOP(out_mem, compute_sobel()); }
static void wb_sobel(void)     { VEC_STRIP_LOOP(out_wb, vec_sobel()); }

static void naive_census(void) { NAIVE_LOOP(out_naive, k_census); }
static void opt_census(void)   { OPT_LOOP(out_opt, k_census); }
static void mem_census(void)   { MEM_LOOP(out_mem, compute_census()); }
static void wb_census(void)    { VEC_STRIP_LOOP(out_wb, vec_census()); }

static void naive_erode(void)  { NAIVE_LOOP(out_naive, k_erode); }
static void opt_erode(void)    { OPT_LOOP(out_opt, k_erode); }
static void mem_erode(void)    { MEM_LOOP(out_mem, compute_erode()); }
static void wb_erode(void)     { VEC_STRIP_LOOP(out_wb, vec_erode()); }

static void naive_gauss(void)  { NAIVE_LOOP(out_naive, k_gauss); }
static void opt_gauss(void)    { OPT_LOOP(out_opt, k_gauss); }
static void mem_gauss(void)    { MEM_LOOP(out_mem, compute_gauss()); }
static void wb_gauss(void)     { VEC_STRIP_LOOP(out_wb, vec_gauss()); }

static void naive_median(void) { NAIVE_LOOP(out_naive, k_median); }
static void opt_median(void)   { OPT_LOOP(out_opt, k_median); }
static void mem_median(void)   { MEM_LOOP(out_mem, compute_median()); }
static void wb_median(void)    { VEC_STRIP_LOOP(out_wb, vec_median()); }

static void naive_canny(void)  { NAIVE_LOOP(out_naive, k_canny_nms); }
static void opt_canny(void)    { OPT_LOOP(out_opt, k_canny_nms); }
static void mem_canny(void)    { MEM_LOOP(out_mem, compute_canny_nms()); }
static void wb_canny(void)     { VEC_STRIP_LOOP(out_wb, vec_canny_nms()); }

static int run_kernel(const char *kern,
                      void (*naive_fn)(void),
                      void (*opt_fn)(void),
                      void (*mem_fn)(void),
                      void (*wb_fn)(void))
{
    unsigned long t0, t1, i0, i1;
    unsigned chk, chk_opt, chk_mem, chk_wb;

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
    mem_fn();
    t1 = rdcycle(); i1 = rdinstret();
    report_timing(kern, "vecfu_mem", t1 - t0, i1 - i0);
    if (cmp_out(out_naive, out_mem, kern)) {
        piccolo_printf("KERN %s verify FAIL vecfu_mem\n", kern);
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
    report_timing(kern, "wb_vec_drain", t1 - t0, i1 - i0);
    if (!wait_complete()) {
        piccolo_printf("KERN %s COMPLETE_FAIL drain\n", kern);
        return 1;
    }
    report_stat(kern);
    if (cmp_out(out_naive, out_wb, kern)) {
        piccolo_printf("KERN %s verify FAIL wb_vec_drain\n", kern);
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
    report_timing(kern, "wb_vec_e2e", t1 - t0, i1 - i0);
    if (!wait_complete()) {
        piccolo_printf("KERN %s COMPLETE_FAIL e2e\n", kern);
        return 1;
    }
    if (cmp_out(out_naive, out_wb, kern)) {
        piccolo_printf("KERN %s verify FAIL wb_vec_e2e\n", kern);
        return 1;
    }

    chk = checksum_out(out_naive);
    chk_opt = checksum_out(out_opt);
    chk_mem = checksum_out(out_mem);
    chk_wb = checksum_out(out_wb);
    if (chk == 0 || chk_opt != chk || chk_mem != chk || chk_wb != chk) {
        piccolo_printf("KERN %s GOLDEN FAIL checksum naive=%u opt=%u mem=%u wb=%u\n",
                       kern, chk, chk_opt, chk_mem, chk_wb);
        return 1;
    }
    piccolo_printf("KERN %s GOLDEN PASS checksum=%u\n", kern, chk);
    piccolo_printf("KERN %s verify PASS\n", kern);
    return 0;
}

int main(void)
{
    int fails = 0;

    fill_image();
    load_sobel_weights();
    load_gauss_weights();
    piccolo_printf("VECK_BEGIN img=%d k=%d p=%d nwin=%d nbeats=%d scalar -O3\n",
                   IMG, K, P, NWIN, NBEATS);

    fails += run_kernel("sobel",  naive_sobel,  opt_sobel,  mem_sobel,  wb_sobel);
    fails += run_kernel("census", naive_census, opt_census, mem_census, wb_census);
    fails += run_kernel("erode",  naive_erode,  opt_erode,  mem_erode,  wb_erode);
    fails += run_kernel("gauss",  naive_gauss,  opt_gauss,  mem_gauss,  wb_gauss);
    fails += run_kernel("median", naive_median, opt_median, mem_median, wb_median);
    fails += run_kernel("canny",  naive_canny,  opt_canny,  mem_canny,  wb_canny);

    if (fails) {
        piccolo_printf("window_poc_vec_kernels: FAIL fails=%d\n", fails);
        piccolo_fail(fails);
    }
    piccolo_printf("window_poc_vec_kernels: PASS img=%d nwin=%d\n", IMG, NWIN);
    piccolo_pass();
    return 0;
}
