/* Roofline benchmark — one MODE per ELF. E8 RTL, LPACE=0, no RTL changes.
 *   piccolo-clang -O2 -DWIN_IMG=16|128 -DWIN_K=3 -DWIN_P=8 -DMODE_C2_DSTART …
 * Optional: -DWARM_CACHE=1 (skip 64 KiB D$ scrub before t0).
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

#if defined(MODE_C1)
#define ROOF_MODE_NAME "C1"
#elif defined(MODE_C1_IMG)
#define ROOF_MODE_NAME "C1_img"
#elif defined(MODE_C2_DSTART)
#define ROOF_MODE_NAME "C2_dstart"
#elif defined(MODE_C2_DSTART_DRAIN)
#define ROOF_MODE_NAME "C2_dstart_drain"
#elif defined(MODE_C2_ORACLE)
#define ROOF_MODE_NAME "C2_oracle"
#elif defined(MODE_C2_ORACLE_DRAIN)
#define ROOF_MODE_NAME "C2_oracle_drain"
#elif defined(MODE_C2_SRAM)
#define ROOF_MODE_NAME "C2_sram"
#elif defined(MODE_C_SW)
#define ROOF_MODE_NAME "C_sw"
#elif defined(MODE_C_PREP)
#define ROOF_MODE_NAME "C_PREP"
#else
#error "Define exactly one of MODE_C1, MODE_C1_IMG, MODE_C2_DSTART, MODE_C2_DSTART_DRAIN, MODE_C2_ORACLE, MODE_C2_ORACLE_DRAIN, MODE_C2_SRAM, MODE_C_SW, MODE_C_PREP"
#endif

#define STALL_CYCLES 5000000ul
/* rdcycle budget for __win_wait_frozen (128×128 D$ feed can be ~1e7 cyc). */
#if IMG >= 128
#define FROZEN_MAX_CYC 25000000ul
#define SUM_WAIT_CYC  500000ul
#else
#define FROZEN_MAX_CYC 2000000ul
#define SUM_WAIT_CYC  100000ul
#endif

static uint8_t image[IMG][IMG];
static uint64_t beats[NBEATS] __attribute__((aligned(8)));
static uint32_t out_sums[NWIN];
static uint8_t dcache_scrub[65536] __attribute__((aligned(64)));

static int g_steady, g_i, g_j, g_r;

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

static void reset_window_walk(void)
{
    g_steady = 0;
    g_i = 0;
    g_j = 0;
    g_r = 0;
}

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

static void flush_dcache_cold(void)
{
    volatile uint32_t sink = 0;
    unsigned i;
    for (i = 0; i < sizeof(dcache_scrub); i += 64)
        sink ^= *(volatile uint32_t *)&dcache_scrub[i];
    (void)sink;
}

#ifndef WARM_CACHE
static void cache_before_timing(void)
{
    flush_dcache_cold();
}
#else
static void cache_before_timing(void) { }
#endif

static int wait_frozen_timed(void)
{
    unsigned long t0 = rdcycle();
    for (;;) {
        if (__win_stat_sel(11) & 1u)
            return 1;
        if (rdcycle() - t0 > FROZEN_MAX_CYC)
            return 0;
    }
}

static uint32_t pop_sum_blocking(void)
{
    for (;;) {
        if (__win_stat_sel(10) & 1u)
            return __win_stat_sel(9);
    }
}

static uint32_t pop_sum_with_timeout(unsigned long max_cyc)
{
    unsigned long t0 = rdcycle();
    for (;;) {
        if (__win_stat_sel(10) & 1u)
            return __win_stat_sel(9);
        if (rdcycle() - t0 > max_cyc)
            return UINT32_MAX;
    }
}

static void drain_all_sums_timed(void)
{
    int n;
    for (n = 0; n < NWIN; n++) {
        uint32_t s = pop_sum_with_timeout(SUM_WAIT_CYC);
        out_sums[n] = (s == UINT32_MAX) ? 0u : s;
        if (s == UINT32_MAX)
            break;
    }
}

static uint32_t ref_sum_for_window(int row0, int col0)
{
    int r, c;
    uint32_t s = 0;
    for (r = 0; r < K; r++)
        for (c = 0; c < K; c++)
            s += image[row0 + r][col0 + c];
    return s;
}

static int verify_out_sums_golden(void)
{
    int n, row0, col0, fails = 0;
    reset_window_walk();
    for (n = 0; n < NWIN; n++) {
        uint32_t exp;
        next_window(&row0, &col0);
        exp = ref_sum_for_window(row0, col0);
        if (out_sums[n] != exp) {
            if (fails < 4)
                piccolo_printf("golden sum[%d] got=%u exp=%u\n", n,
                               (unsigned)out_sums[n], (unsigned)exp);
            fails++;
        }
    }
    return fails;
}

static int verify_fu_golden_after_run(void)
{
    int n, row0, col0, fails = 0;
    reset_window_walk();
    for (n = 0; n < NWIN; n++) {
        uint32_t exp, got;
        unsigned long t0 = rdcycle();
        next_window(&row0, &col0);
        exp = ref_sum_for_window(row0, col0);
        got = pop_sum_with_timeout(STALL_CYCLES);
        if (got == UINT32_MAX)
            return NWIN + 1;
        if (got != exp) {
            if (fails < 4)
                piccolo_printf("fu sum[%d] got=%u exp=%u\n", n,
                               (unsigned)got, (unsigned)exp);
            fails++;
        }
    }
    return fails;
}

static void sw_compute_all_windows(void)
{
    int n, row0, col0;
    reset_window_walk();
    for (n = 0; n < NWIN; n++) {
        next_window(&row0, &col0);
        out_sums[n] = ref_sum_for_window(row0, col0);
    }
}

#if defined(MODE_C1)
static unsigned long run_timed(void)
{
    unsigned long t0, t1;
    volatile uint32_t sink = 0;
    unsigned i;
    cache_before_timing();
    t0 = rdcycle();
    for (i = 0; i < NBEATS; i++) {
        const volatile uint32_t *p = (const volatile uint32_t *)&beats[i];
        sink ^= p[0];
        sink ^= p[1];
    }
    t1 = rdcycle();
    (void)sink;
    return t1 - t0;
}
#elif defined(MODE_C1_IMG)
static unsigned long run_timed(void)
{
    unsigned long t0, t1;
    volatile uint32_t sink = 0;
    int r, c;
    cache_before_timing();
    t0 = rdcycle();
    for (r = 0; r < IMG; r++)
        for (c = 0; c < IMG; c++)
            sink ^= image[r][c];
    t1 = rdcycle();
    (void)sink;
    return t1 - t0;
}
#elif defined(MODE_C2_DSTART)
static unsigned long run_timed(void)
{
    unsigned long t0, t1;
    cache_before_timing();
    t0 = rdcycle();
    __win_start(beats, NBEATS);
    if (!wait_frozen_timed())
        return 0;
    t1 = rdcycle();
    return t1 - t0;
}
#elif defined(MODE_C2_DSTART_DRAIN)
static unsigned long run_timed(void)
{
    unsigned long t0, t1;
    cache_before_timing();
    t0 = rdcycle();
    __win_start(beats, NBEATS);
    if (!wait_frozen_timed())
        return 0;
    drain_all_sums_timed();
    t1 = rdcycle();
    return t1 - t0;
}
#elif defined(MODE_C2_ORACLE)
static unsigned long run_timed(void)
{
    unsigned long t0, t1;
    cache_before_timing();
    t0 = rdcycle();
    __win_lstart(NBEATS);
    if (!wait_frozen_timed())
        return 0;
    t1 = rdcycle();
    return t1 - t0;
}
#elif defined(MODE_C2_ORACLE_DRAIN)
static unsigned long run_timed(void)
{
    unsigned long t0, t1;
    cache_before_timing();
    t0 = rdcycle();
    __win_lstart(NBEATS);
    if (!wait_frozen_timed())
        return 0;
    drain_all_sums_timed();
    t1 = rdcycle();
    return t1 - t0;
}
#elif defined(MODE_C2_SRAM)
static unsigned long run_timed(void)
{
    unsigned long t0, t1;
    cache_before_timing();
    t0 = rdcycle();
    __win_preload(beats, NBEATS);
    __win_lstart(NBEATS);
    if (!wait_frozen_timed())
        return 0;
    t1 = rdcycle();
    return t1 - t0;
}
#elif defined(MODE_C_SW)
static unsigned long run_timed(void)
{
    unsigned long t0, t1;
    cache_before_timing();
    t0 = rdcycle();
    sw_compute_all_windows();
    t1 = rdcycle();
    return t1 - t0;
}
#elif defined(MODE_C_PREP)
static unsigned long run_timed(void)
{
    unsigned long t0, t1;
    volatile uint32_t sink = 0;
    unsigned i;
    cache_before_timing();
    t0 = rdcycle();
    preprocess_beats();
    t1 = rdcycle();
    for (i = 0; i < NBEATS; i++) {
        const volatile uint32_t *p = (const volatile uint32_t *)&beats[i];
        sink ^= p[0];
        sink ^= p[1];
    }
    (void)sink;
    return t1 - t0;
}
#endif

int main(void)
{
    unsigned long cycles;
    unsigned lbusy = 0, lidle = 0, mbusy = 0, midle = 0;
    int golden_fail = 0;

    fill_image();
#if !defined(MODE_C_PREP)
    preprocess_beats();
#endif
    piccolo_printf("ROOF_BEGIN: mode=%s img=%d nbeats=%d nwin=%d\n",
                   ROOF_MODE_NAME, IMG, NBEATS, NWIN);

#if defined(MODE_C2_DSTART) || defined(MODE_C2_DSTART_DRAIN) || \
    defined(MODE_C2_SRAM)
    __win_cfg(K, P, IMG);
    __win_clear_perf();
#elif defined(MODE_C2_ORACLE) || defined(MODE_C2_ORACLE_DRAIN)
    __win_cfg(K, P, IMG);
    __win_preload(beats, NBEATS);
    __win_clear_perf();
#endif

    cycles = run_timed();

#if defined(MODE_C2_DSTART) || defined(MODE_C2_DSTART_DRAIN) || \
    defined(MODE_C2_ORACLE) || defined(MODE_C2_ORACLE_DRAIN) || \
    defined(MODE_C2_SRAM)
    if (cycles == 0) {
        piccolo_printf("ROOF: mode=%s img=%d warm=%d cycles=0 golden=FAIL freeze\n",
                       ROOF_MODE_NAME, IMG,
#ifdef WARM_CACHE
                       1
#else
                       0
#endif
        );
        piccolo_fail(1);
    }
    lbusy = __win_stat_sel(1);
    lidle = __win_stat_sel(2);
    mbusy = __win_stat_sel(4);
    midle = __win_stat_sel(5);
#endif

#if defined(MODE_C2_DSTART_DRAIN) || defined(MODE_C2_ORACLE_DRAIN)
    golden_fail = verify_out_sums_golden();
#elif defined(MODE_C_SW)
    golden_fail = verify_out_sums_golden();
#elif defined(MODE_C2_DSTART) || defined(MODE_C2_ORACLE) || defined(MODE_C2_SRAM)
    golden_fail = verify_fu_golden_after_run();
#endif

    piccolo_printf(
        "ROOF: mode=%s img=%d warm=%d cycles=%u golden=%s "
        "mkLine=%u/%u mkMerge=%u/%u\n",
        ROOF_MODE_NAME, IMG,
#ifdef WARM_CACHE
        1,
#else
        0,
#endif
        (unsigned)cycles, golden_fail ? "FAIL" : "PASS",
        lbusy, lidle, mbusy, midle);

    if (golden_fail)
        piccolo_fail(golden_fail < 200 ? golden_fail : 200);
    piccolo_pass();
    return 0;
}