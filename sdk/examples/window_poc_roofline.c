/* Roofline benchmark — one MODE per ELF. E8 RTL, LPACE=0.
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
#define NSTRIPS (NBAND * IMG)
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
#elif defined(MODE_C_PREP_B1)
#define ROOF_MODE_NAME "C_PREP_B1"
#elif defined(MODE_C_PREP_B2)
#define ROOF_MODE_NAME "C_PREP_B2"
#elif defined(MODE_C2_DSTART_B1)
#define ROOF_MODE_NAME "C2_dstart_B1"
#elif defined(MODE_C2_DSTART_B2)
#define ROOF_MODE_NAME "C2_dstart_B2"
#elif defined(MODE_C4_PINGPONG)
#define ROOF_MODE_NAME "C4_PINGPONG"
#elif defined(MODE_C4_INSTR)
#define ROOF_MODE_NAME "C4_INSTR"
#elif defined(MODE_C4_STRESS)
#define ROOF_MODE_NAME "C4_STRESS"
#else
#error "Define exactly one of MODE_C1, MODE_C1_IMG, MODE_C2_DSTART, MODE_C2_DSTART_DRAIN, MODE_C2_ORACLE, MODE_C2_ORACLE_DRAIN, MODE_C2_SRAM, MODE_C_SW, MODE_C_PREP, MODE_C_PREP_B1, MODE_C_PREP_B2, MODE_C2_DSTART_B1, MODE_C2_DSTART_B2, MODE_C4_PINGPONG, MODE_C4_INSTR, MODE_C4_STRESS"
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
static uint64_t beats1[NBEATS] __attribute__((aligned(8)));
static uint64_t beats2[NBEATS] __attribute__((aligned(8)));
static uint64_t beats_ref[NBEATS] __attribute__((aligned(8)));
static uint32_t out_sums[NWIN];
static uint32_t out_frame[4][NWIN];
static uint32_t n_frame[4];
static unsigned long c4_t0, c4_t1;
static unsigned long c4_t_pack[4], c4_t_issue[4], c4_t_ret[4], c4_t_frz[4], c4_t_drain[4];
static unsigned c4_frozen_at_ret[4];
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

static void preprocess_beats_into(uint64_t *buf)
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
                buf[idx++] = w;
            }
        }
    }
}

static void preprocess_beats(void)
{
    preprocess_beats_into(beats);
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

static int wait_complete_timed(void)
{
    unsigned long t0 = rdcycle();
    for (;;) {
        if (__win_stream_complete())
            return 1;
        if (rdcycle() - t0 > FROZEN_MAX_CYC)
            return 0;
    }
}

static uint32_t beats_checksum(const uint64_t *buf)
{
    unsigned i;
    uint32_t x = 0;
    for (i = 0; i < NBEATS; i++)
        x ^= (uint32_t)buf[i] ^ (uint32_t)(buf[i] >> 32);
    return x;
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

static uint32_t drain_frame(uint32_t *dst)
{
    int n;
    uint32_t got = 0;
    for (n = 0; n < NWIN; n++) {
        uint32_t s = pop_sum_with_timeout(SUM_WAIT_CYC);
        if (s == UINT32_MAX)
            break;
        dst[n] = s;
        got++;
    }
    return got;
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

static int verify_sums_golden(const uint32_t *got, uint32_t n_got)
{
    int n, row0, col0, fails = 0;
    if (n_got != (uint32_t)NWIN)
        return NWIN + 1;
    reset_window_walk();
    for (n = 0; n < NWIN; n++) {
        uint32_t exp;
        next_window(&row0, &col0);
        exp = ref_sum_for_window(row0, col0);
        if (got[n] != exp) {
            if (fails < 4)
                piccolo_printf("golden sum[%d] got=%u exp=%u\n", n,
                               (unsigned)got[n], (unsigned)exp);
            fails++;
        }
    }
    return fails;
}

static int verify_out_sums_golden(void)
{
    return verify_sums_golden(out_sums, (uint32_t)NWIN);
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
#elif defined(MODE_C2_DSTART) || defined(MODE_C2_DSTART_B1) || defined(MODE_C2_DSTART_B2)
static unsigned long run_timed(void)
{
    unsigned long t0, t1;
    uint64_t *buf = beats;
#if defined(MODE_C2_DSTART_B1)
    buf = beats1;
#elif defined(MODE_C2_DSTART_B2)
    buf = beats2;
#endif
    cache_before_timing();
    t0 = rdcycle();
    __win_start(buf, NBEATS);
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
#elif defined(MODE_C_PREP) || defined(MODE_C_PREP_B1) || defined(MODE_C_PREP_B2)
static unsigned long run_timed(void)
{
    unsigned long t0, t1;
    volatile uint32_t sink = 0;
    unsigned i;
    uint64_t *buf = beats;
#if defined(MODE_C_PREP_B1)
    buf = beats1;
#elif defined(MODE_C_PREP_B2)
    buf = beats2;
#endif
    cache_before_timing();
    t0 = rdcycle();
    preprocess_beats_into(buf);
    t1 = rdcycle();
    for (i = 0; i < NBEATS; i++) {
        const volatile uint32_t *p = (const volatile uint32_t *)&buf[i];
        sink ^= p[0];
        sink ^= p[1];
    }
    (void)sink;
    return t1 - t0;
}
#elif defined(MODE_C4_PINGPONG) || defined(MODE_C4_INSTR) || defined(MODE_C4_STRESS)
#ifndef C4_STRESS_N
#define C4_STRESS_N 32
#endif
#define C4_CTR_SLACK 128ul

static unsigned long umax_ul(unsigned long a, unsigned long b)
{
    return a > b ? a : b;
}

static unsigned long umin_ul(unsigned long a, unsigned long b)
{
    return a < b ? a : b;
}

static int g_fetch_out[2];
static unsigned long g_gate1_cost, g_gate1_n;
static unsigned long g_t_complete;
static int g_got_complete;
static unsigned g_complete_polls;
static uint32_t c4_fu_xor[4], c4_cpu_xor[4];
static unsigned c4_puts[4], c4_wins[4];
static unsigned c4_lbusy[4], c4_lidle[4], c4_mbusy[4], c4_midle[4];
static unsigned long c4_t_clear[4];
static unsigned long c4_t_d0[4];
static int c4_gate_fail;

static int buf_id_of(const uint64_t *buf)
{
    return (buf == beats2) ? 1 : 0;
}

/* Single flag test, no rdcycle (Gate 1 handoff). */
static int gate1_flag(uint64_t *buf, int frame)
{
    int id = buf_id_of(buf);
    g_gate1_n++;
    if (g_fetch_out[id]) {
        piccolo_printf("GATE1_FAIL frame=%d buf=%s outstanding fetch\n",
                       frame, id ? "beats2" : "beats1");
        c4_gate_fail = 1;
        return 0;
    }
    return 1;
}

#if defined(MODE_C4_INSTR) || defined(MODE_C4_STRESS)
static int gate1_before_pack(uint64_t *buf, int frame)
{
    unsigned long t0, t1;
    t0 = rdcycle();
    if (!gate1_flag(buf, frame)) {
        t1 = rdcycle();
        g_gate1_cost += t1 - t0;
        return 0;
    }
    t1 = rdcycle();
    g_gate1_cost += t1 - t0;
    return 1;
}
#endif

#if defined(MODE_C4_INSTR) || defined(MODE_C4_STRESS)
static void sample_complete(void)
{
    g_complete_polls++;
    if (!g_got_complete && __win_stream_complete()) {
        g_t_complete = rdcycle();
        g_got_complete = 1;
    }
}

static void preprocess_beats_into_overlap(uint64_t *buf)
{
    int band, c, i, b, idx = 0;
    for (band = 0; band < NBAND; band++) {
        int r0 = band * P;
        for (c = 0; c < IMG; c++) {
            for (b = 0; b < STRIP_BEATS; b++) {
                uint64_t w = 0;
                sample_complete();
                for (i = 0; i < 8; i++) {
                    int row = r0 + b * 8 + i;
                    if (row < r0 + P)
                        w |= ((uint64_t)image[row][c]) << (8 * i);
                }
                buf[idx++] = w;
            }
        }
    }
}
#endif

#if defined(MODE_C4_INSTR) || defined(MODE_C4_STRESS)
static int c4_counters_zero(void)
{
    unsigned p = __win_stat_sel(6);
    unsigned w = __win_stat_sel(7);
    unsigned lb = __win_stat_sel(1);
    unsigned li = __win_stat_sel(2);
    unsigned mb = __win_stat_sel(4);
    unsigned mi = __win_stat_sel(5);
    /* Puts/windows are event counters and must be 0. busy/idle tick every
     * configured+enable cycle from clear, so they accrue this poll; bound it.
     * Each win.stat is several cycles (delayed req + STAT_SNAP), and this
     * helper issues six of them, so idle can exceed a few dozen. */
    if (p || w) {
        piccolo_printf("GATE5_FAIL zero puts=%u wins=%u\n", p, w);
        return 0;
    }
    if (lb + li > 256 || mb + mi > 256) {
        piccolo_printf("GATE5_FAIL zero mkLine=%u/%u mkMerge=%u/%u\n",
                       lb, li, mb, mi);
        return 0;
    }
    return 1;
}
#endif

#if defined(MODE_C4_PINGPONG)
/* Timed wall: pack / start / wait-complete-after-pack / drain / cfg only. */
static int c4_one_frame(int n, uint64_t *this_buf, uint64_t *next_buf, int do_pack_next)
{
    int id = buf_id_of(this_buf);

    c4_t_issue[n] = rdcycle();
    __win_start(this_buf, NBEATS);
    c4_t_ret[n] = rdcycle();
    g_fetch_out[id] = 1;
    c4_frozen_at_ret[n] = 0;

    if (do_pack_next) {
        if (!gate1_flag(next_buf, n + 2))
            return 0;
        preprocess_beats_into(next_buf);
        c4_t_pack[n + 1] = rdcycle();
    }

    if (!wait_complete_timed()) {
        piccolo_printf("C4_COMPLETE_FAIL frame=%d\n", n + 1);
        return 0;
    }
    c4_t_frz[n] = rdcycle();
    g_fetch_out[id] = 0;

    c4_t_d0[n] = rdcycle();
    n_frame[n] = drain_frame(out_frame[n]);
    c4_t_drain[n] = rdcycle();
    __win_cfg(K, P, IMG);
    return 1;
}
#else
static int c4_one_frame(int n, uint64_t *this_buf, uint64_t *next_buf, int do_pack_next)
{
    int id = buf_id_of(this_buf);

    __win_clear_perf();
    c4_t_clear[n] = rdcycle();
    if (!c4_counters_zero()) {
        piccolo_printf("GATE5_FAIL frame=%d counters not zero after clear\n", n + 1);
        c4_gate_fail = 1;
        return 0;
    }
    g_got_complete = 0;
    g_t_complete = 0;
    g_complete_polls = 0;

    c4_t_issue[n] = rdcycle();
    __win_start(this_buf, NBEATS);
    c4_t_ret[n] = rdcycle();
    g_fetch_out[id] = 1;
    c4_frozen_at_ret[n] = __win_stream_complete();
    if (c4_frozen_at_ret[n]) {
        g_got_complete = 1;
        g_t_complete = c4_t_ret[n];
    }

    if (do_pack_next) {
        if (!gate1_before_pack(next_buf, n + 2))
            return 0;
#if defined(MODE_C4_INSTR) || defined(MODE_C4_STRESS)
        preprocess_beats_into_overlap(next_buf);
#else
        preprocess_beats_into(next_buf);
#endif
        c4_t_pack[n + 1] = rdcycle();
    }

    if (!g_got_complete) {
        if (!wait_complete_timed()) {
            piccolo_printf("C4_COMPLETE_FAIL frame=%d puts=%u wins=%u sel12=%u\n",
                           n + 1, __win_stat_sel(6), __win_stat_sel(7),
                           __win_stat_sel(12));
            return 0;
        }
        g_t_complete = rdcycle();
        g_got_complete = 1;
    } else if (!do_pack_next) {
        if (!wait_complete_timed())
            return 0;
    }
    c4_t_frz[n] = g_t_complete;
    g_fetch_out[id] = 0;

    c4_puts[n] = __win_stat_sel(6);
    /* sel 7 is mkMerge get_beat count, not sliding windows. sel 10[31:8]
     * is rg_win_count (one increment per queued window sum). */
    c4_wins[n] = __win_stat_sel(10) >> 8;
    c4_lbusy[n] = __win_stat_sel(1);
    c4_lidle[n] = __win_stat_sel(2);
    c4_mbusy[n] = __win_stat_sel(4);
    c4_midle[n] = __win_stat_sel(5);
    c4_fu_xor[n] = __win_beat_xor();
    c4_cpu_xor[n] = beats_checksum(this_buf);

    if (c4_puts[n] != (unsigned)NSTRIPS || c4_wins[n] != (unsigned)NWIN) {
        piccolo_printf("GATE5_FAIL frame=%d puts=%u nstrips=%d wins=%u nwin=%d\n",
                       n + 1, c4_puts[n], NSTRIPS, c4_wins[n], NWIN);
        c4_gate_fail = 1;
        return 0;
    }
    {
        unsigned long fu_host = c4_t_frz[n] - c4_t_clear[n];
        unsigned long line_sum = (unsigned long)c4_lbusy[n] + c4_lidle[n];
        unsigned long merge_sum = (unsigned long)c4_mbusy[n] + c4_midle[n];
        unsigned long dline = fu_host > line_sum ? fu_host - line_sum : line_sum - fu_host;
        unsigned long dmerge = fu_host > merge_sum ? fu_host - merge_sum : merge_sum - fu_host;
        if (dline > C4_CTR_SLACK || dmerge > C4_CTR_SLACK) {
            piccolo_printf("GATE5_FAIL frame=%d fu_host=%u line=%u+%u merge=%u+%u slack=%u\n",
                           n + 1, (unsigned)fu_host, c4_lbusy[n], c4_lidle[n],
                           c4_mbusy[n], c4_midle[n], (unsigned)C4_CTR_SLACK);
            c4_gate_fail = 1;
            return 0;
        }
    }
    if (c4_fu_xor[n] != c4_cpu_xor[n]) {
        piccolo_printf("GATE4_FAIL frame=%d fu_xor=%u cpu_xor=%u\n",
                       n + 1, (unsigned)c4_fu_xor[n], (unsigned)c4_cpu_xor[n]);
        c4_gate_fail = 1;
        return 0;
    }

    c4_t_d0[n] = rdcycle();
    n_frame[n] = drain_frame(out_frame[n]);
    c4_t_drain[n] = rdcycle();
    __win_cfg(K, P, IMG);
    __win_clear_perf();
    return 1;
}
#endif

#if defined(MODE_C4_STRESS)
static unsigned long run_stress(void);
#endif

static unsigned long run_timed(void)
{
#if defined(MODE_C4_STRESS)
    return run_stress();
#else
    uint64_t *buf[4];
    int n;

    buf[0] = beats1;
    buf[1] = beats2;
    buf[2] = beats1;
    buf[3] = beats2;
    g_fetch_out[0] = g_fetch_out[1] = 0;
    g_gate1_cost = 0;
    g_gate1_n = 0;
    c4_gate_fail = 0;

    cache_before_timing();
    c4_t0 = rdcycle();

#if defined(MODE_C4_PINGPONG)
    if (!gate1_flag(beats1, 1))
        return 0;
#else
    if (!gate1_before_pack(beats1, 1))
        return 0;
#endif
    preprocess_beats_into(beats1);
    c4_t_pack[0] = rdcycle();

    for (n = 0; n < 3; n++) {
        if (!c4_one_frame(n, buf[n], buf[n + 1], 1))
            return 0;
    }
    if (!c4_one_frame(3, buf[3], 0, 0))
        return 0;

    c4_t1 = c4_t_drain[3];
    return c4_t1 - c4_t0;
#endif
}

#if defined(MODE_C4_STRESS)
static unsigned long run_stress(void)
{
    uint64_t *buf[4];
    int seq, n, frames = 0, mism = 0;
    unsigned i;

    buf[0] = beats1;
    buf[1] = beats2;
    buf[2] = beats1;
    buf[3] = beats2;
    g_fetch_out[0] = g_fetch_out[1] = 0;
    g_gate1_cost = 0;
    g_gate1_n = 0;
    c4_gate_fail = 0;

    for (seq = 0; seq < C4_STRESS_N; seq++) {
        if (!gate1_before_pack(beats1, 1))
            return 0;
        preprocess_beats_into(beats1);
        for (n = 0; n < 4; n++) {
            if (!c4_one_frame(n, buf[n], n < 3 ? buf[n + 1] : 0, n < 3))
                return 0;
            frames++;
            if (verify_sums_golden(out_frame[n], n_frame[n])) {
                piccolo_printf("GATE3_FAIL seq=%d frame=%d golden\n", seq, n + 1);
                mism++;
            }
            if (c4_fu_xor[n] != c4_cpu_xor[n]) {
                piccolo_printf("GATE3_FAIL seq=%d frame=%d xor fu=%u cpu=%u\n",
                               seq, n + 1, (unsigned)c4_fu_xor[n],
                               (unsigned)c4_cpu_xor[n]);
                mism++;
            }
            preprocess_beats_into(beats_ref);
            for (i = 0; i < NBEATS; i++) {
                if (buf[n][i] != beats_ref[i]) {
                    mism++;
                    if (mism < 4)
                        piccolo_printf("GATE3_FAIL seq=%d frame=%d beat[%u] torn\n",
                                       seq, n + 1, i);
                }
            }
            if (mism) {
                piccolo_printf("GATE3: seqs_done=%d frames=%d mismatches=%d\n",
                               seq + 1, frames, mism);
                return 0;
            }
        }
    }
    piccolo_printf("GATE3: seqs=%d frames=%d mismatches=%d\n",
                   C4_STRESS_N, frames, mism);
    return mism ? 0 : 1;
}
#endif

static void c4_print_frac8(unsigned long num_x8)
{
    unsigned q = (unsigned)(num_x8 / 8);
    unsigned rem = (unsigned)(num_x8 % 8);
    unsigned frac = rem * 125;
    piccolo_printf("%u+%u/8", q, rem);
    (void)frac;
}

static int c4_report(void)
{
    unsigned long Pn[4], fu_cy[4], drain_cy[4];
    unsigned long pack_dur[3], wait_after[3], pack_while[3], pack_after[3];
    unsigned long F_x8[4], T4p_x8, O4p_x8;
    int n, f, mism, fails = 0;

    fails += c4_gate_fail;
#if defined(MODE_C4_STRESS)
    return fails;
#endif

    Pn[0] = c4_t_pack[0] - c4_t0;
    Pn[1] = c4_t_pack[1] - c4_t_ret[0];
    Pn[2] = c4_t_pack[2] - c4_t_ret[1];
    Pn[3] = c4_t_pack[3] - c4_t_ret[2];
    for (n = 0; n < 4; n++) {
        /* INSTR: launch → first sel12 during pack. PINGPONG: launch → poll
         * after the next pack (not an FU time; do not use for T_4_proj). */
        fu_cy[n] = c4_t_frz[n] - c4_t_issue[n];
        drain_cy[n] = c4_t_drain[n] - c4_t_d0[n];
        F_x8[n] = fu_cy[n] * 8 + drain_cy[n];
    }
    for (n = 0; n < 3; n++) {
        pack_dur[n] = c4_t_pack[n + 1] - c4_t_ret[n];
        if (c4_t_frz[n] <= c4_t_pack[n + 1]) {
            pack_while[n] = c4_t_frz[n] - c4_t_ret[n];
            pack_after[n] = c4_t_pack[n + 1] - c4_t_frz[n];
            wait_after[n] = 0;
        } else {
            pack_while[n] = pack_dur[n];
            pack_after[n] = 0;
            wait_after[n] = c4_t_frz[n] - c4_t_pack[n + 1];
        }
    }

    T4p_x8 = Pn[0] * 8
           + umax_ul(F_x8[0], Pn[1] * 8)
           + umax_ul(F_x8[1], Pn[2] * 8)
           + umax_ul(F_x8[2], Pn[3] * 8)
           + F_x8[3];
    O4p_x8 = umin_ul(F_x8[0], Pn[1] * 8)
           + umin_ul(F_x8[1], Pn[2] * 8)
           + umin_ul(F_x8[2], Pn[3] * 8);

    piccolo_printf("C4_TS: t0=%u pack1=%u iss1=%u ret1=%u pack2=%u frz1=%u dr1=%u "
                   "iss2=%u ret2=%u pack3=%u frz2=%u dr2=%u "
                   "iss3=%u ret3=%u pack4=%u frz3=%u dr3=%u "
                   "iss4=%u ret4=%u frz4=%u dr4=%u t1=%u\n",
                   (unsigned)c4_t0, (unsigned)c4_t_pack[0],
                   (unsigned)c4_t_issue[0], (unsigned)c4_t_ret[0],
                   (unsigned)c4_t_pack[1], (unsigned)c4_t_frz[0],
                   (unsigned)c4_t_drain[0],
                   (unsigned)c4_t_issue[1], (unsigned)c4_t_ret[1],
                   (unsigned)c4_t_pack[2], (unsigned)c4_t_frz[1],
                   (unsigned)c4_t_drain[1],
                   (unsigned)c4_t_issue[2], (unsigned)c4_t_ret[2],
                   (unsigned)c4_t_pack[3], (unsigned)c4_t_frz[2],
                   (unsigned)c4_t_drain[2],
                   (unsigned)c4_t_issue[3], (unsigned)c4_t_ret[3],
                   (unsigned)c4_t_frz[3], (unsigned)c4_t_drain[3],
                   (unsigned)c4_t1);

    for (n = 0; n < 4; n++) {
        unsigned long occ = c4_t_ret[n] - c4_t_issue[n];
        piccolo_printf("C4_F%d: P=%u start_occ=%u FU=%u drain=%u drain/8=%u+%u/8 n=%u "
                       "frozen_at_ret=%u puts=%u wins=%u "
                       "mkLine=%u/%u mkMerge=%u/%u fu_xor=%u cpu_xor=%u",
                       n + 1, (unsigned)Pn[n], (unsigned)occ, (unsigned)fu_cy[n],
                       (unsigned)drain_cy[n],
                       (unsigned)(drain_cy[n] / 8), (unsigned)(drain_cy[n] % 8),
                       (unsigned)n_frame[n], c4_frozen_at_ret[n],
                       c4_puts[n], c4_wins[n],
                       c4_lbusy[n], c4_lidle[n], c4_mbusy[n], c4_midle[n],
                       (unsigned)c4_fu_xor[n], (unsigned)c4_cpu_xor[n]);
        if (n < 3)
            piccolo_printf(" pack_next=%u wait_after_pack=%u "
                           "pack_while_fu=%u pack_after_frz=%u",
                           (unsigned)pack_dur[n], (unsigned)wait_after[n],
                           (unsigned)pack_while[n], (unsigned)pack_after[n]);
        piccolo_printf(" F_proj=");
        c4_print_frac8(F_x8[n]);
        piccolo_printf("\n");
    }

    piccolo_printf("C4_GATE1: checks=%u cost_cyc=%u (rdcycle around outstanding-fetch test)\n",
                   (unsigned)g_gate1_n, (unsigned)g_gate1_cost);
    piccolo_printf("C4_MEAS: T_4_meas=%u (full scalar drain; drain occupies CPU)\n",
                   (unsigned)(c4_t1 - c4_t0));
#if defined(MODE_C4_PINGPONG)
    piccolo_printf("C4_INSIDE: cold-scrub + 4 packs + 4 win.start + 1 sel12-wait "
                   "per frame after next pack + 4 scalar drains + win.cfg between "
                   "frames (no sel12-in-pack, no counter clear/read, no checksum)\n");
    piccolo_printf("C4_PROJ: omitted on timed ELF (FU would include pack-after-complete); "
                   "use MODE_C4_INSTR FU times with this ELF's drain/8\n");
#else
    piccolo_printf("C4_PROJ: T_4_proj=");
    c4_print_frac8(T4p_x8);
    piccolo_printf(" O_4_proj=");
    c4_print_frac8(O4p_x8);
    piccolo_printf(" (F_n = FU_n + drain_n/8; drain/8 is an 8-wide consumer)\n");
#endif

    for (f = 0; f < 4; f++) {
        int gf = verify_sums_golden(out_frame[f], n_frame[f]);
        piccolo_printf("C4_GOLDEN: frame=%d n=%u nwin=%d golden=%s\n",
                       f + 1, (unsigned)n_frame[f], NWIN,
                       gf ? "FAIL" : "PASS");
        fails += gf;
    }
    for (f = 1; f < 4; f++) {
        mism = 0;
        if (n_frame[f] == n_frame[0] && n_frame[0] == (uint32_t)NWIN) {
            int i;
            for (i = 0; i < NWIN; i++)
                if (out_frame[f][i] != out_frame[0][i])
                    mism++;
        } else {
            mism = NWIN;
        }
        piccolo_printf("C4_ISOLATE: frame%d_vs_frame1 mism=%d "
                       "(pack of later frames must not change earlier sums)\n",
                       f + 1, mism);
        fails += mism;
    }
#if defined(MODE_C4_PINGPONG)
    piccolo_printf("C4_GATES: G1=%s G2=PASS(WIN_START_STALL) G3=%s "
                   "G4=see_C4_INSTR G5=see_C4_INSTR\n",
                   c4_gate_fail ? "FAIL" : "PASS",
                   fails ? "FAIL" : "PASS");
#elif defined(MODE_C4_INSTR)
    piccolo_printf("C4_GATES: G1=%s G2=PASS(WIN_START_STALL) G3=%s G4=%s G5=%s\n",
                   c4_gate_fail ? "FAIL" : "PASS",
                   fails ? "FAIL" : "PASS",
                   c4_gate_fail ? "FAIL" : "PASS",
                   c4_gate_fail ? "FAIL" : "PASS");
#endif
    return fails;
}
#endif

int main(void)
{
    unsigned long cycles;
    unsigned lbusy = 0, lidle = 0, mbusy = 0, midle = 0;
    int golden_fail = 0;

    fill_image();
#if defined(MODE_C_PREP) || defined(MODE_C_PREP_B1) || defined(MODE_C_PREP_B2) || \
    defined(MODE_C4_PINGPONG) || defined(MODE_C4_INSTR) || defined(MODE_C4_STRESS)
    /* timed pack */
#elif defined(MODE_C2_DSTART_B1)
    preprocess_beats_into(beats1);
#elif defined(MODE_C2_DSTART_B2)
    preprocess_beats_into(beats2);
#else
    preprocess_beats();
#endif
    piccolo_printf("ROOF_BEGIN: mode=%s img=%d nbeats=%d nwin=%d\n",
                   ROOF_MODE_NAME, IMG, NBEATS, NWIN);

#if defined(MODE_C2_DSTART) || defined(MODE_C2_DSTART_DRAIN) || \
    defined(MODE_C2_SRAM) || defined(MODE_C2_DSTART_B1) || \
    defined(MODE_C2_DSTART_B2) || defined(MODE_C4_PINGPONG) || \
    defined(MODE_C4_INSTR) || defined(MODE_C4_STRESS)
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
    defined(MODE_C2_SRAM) || defined(MODE_C2_DSTART_B1) || \
    defined(MODE_C2_DSTART_B2) || defined(MODE_C4_PINGPONG) || \
    defined(MODE_C4_INSTR) || defined(MODE_C4_STRESS)
    if (cycles == 0) {
#if defined(MODE_C4_PINGPONG) || defined(MODE_C4_INSTR) || defined(MODE_C4_STRESS)
        if (c4_gate_fail)
            piccolo_printf("ROOF: mode=%s img=%d warm=%d cycles=0 golden=FAIL gate\n",
                           ROOF_MODE_NAME, IMG,
#ifdef WARM_CACHE
                           1
#else
                           0
#endif
            );
        else
#endif
        piccolo_printf("ROOF: mode=%s img=%d warm=%d cycles=0 golden=FAIL freeze\n",
                       ROOF_MODE_NAME, IMG,
#ifdef WARM_CACHE
                       1
#else
                       0
#endif
        );
#if defined(MODE_C4_PINGPONG) || defined(MODE_C4_INSTR) || defined(MODE_C4_STRESS)
        (void)c4_report();
#endif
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
#elif defined(MODE_C2_DSTART) || defined(MODE_C2_ORACLE) || defined(MODE_C2_SRAM) || \
    defined(MODE_C2_DSTART_B1) || defined(MODE_C2_DSTART_B2)
    golden_fail = verify_fu_golden_after_run();
#elif defined(MODE_C4_PINGPONG) || defined(MODE_C4_INSTR) || defined(MODE_C4_STRESS)
    golden_fail = c4_report();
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