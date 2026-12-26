/* Drain-modes host: C2_dstart feed + pixel-golden drain.
 *
 *   piccolo-clang -O2 -DWIN_IMG=16 -DWIN_K=3 -DWIN_P=8 examples/window_poc_drain.c
 * Optional:
 *   -DDRAIN_AFTER          drain after sel 12 (default: during the stream)
 *   -DSLOW_DRAIN           delay between windows
 *   -DRAND_STALL           pseudo-random delays
 *   -DWIN_DRAIN_VECTOR     RTL vector consumer; CPU does not win.get
 *   -DMODE_C4              four-frame ping-pong
 *   -DMODE_C4_STRESS       32 sequences of 4 frames
 *   -DINJECT_BAD_PIXEL / -DINJECT_DROP_WIN / -DINJECT_SWAP_WIN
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
#define GET_WAIT_CYC   500000ul
#else
#define FROZEN_MAX_CYC 2000000ul
#define GET_WAIT_CYC   100000ul
#endif

#ifndef C4_STRESS_N
#define C4_STRESS_N 32
#endif

static uint8_t image[IMG][IMG];
static uint8_t gold[NWIN][16];
static uint64_t beats[NBEATS] __attribute__((aligned(8)));
static uint64_t beats1[NBEATS] __attribute__((aligned(8)));
static uint64_t beats2[NBEATS] __attribute__((aligned(8)));
static uint64_t beats_ref[NBEATS] __attribute__((aligned(8)));
static uint8_t dcache_scrub[65536] __attribute__((aligned(64)));
#if defined(DRAIN_AFTER) && !defined(WIN_DRAIN_VECTOR)
static uint8_t saved_win[NWIN][16];
#endif

static int g_steady, g_i, g_j, g_r;
static unsigned g_rng = 1u;

static inline unsigned long rdcycle(void)
{
    unsigned long c;
    __asm__ volatile ("rdcycle %0" : "=r"(c));
    return c;
}

static unsigned rng_next(void)
{
    g_rng = g_rng * 1664525u + 1013904223u;
    return g_rng;
}

static void stall_maybe(void)
{
#if defined(SLOW_DRAIN)
    unsigned long t0 = rdcycle();
    while (rdcycle() - t0 < 32ul)
        ;
#elif defined(RAND_STALL)
    if (rng_next() & 1u) {
        unsigned long n = (rng_next() & 63u) + 1u;
        unsigned long t0 = rdcycle();
        while (rdcycle() - t0 < n)
            ;
    }
#endif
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

static void expected_pixels(int row0, int col0, uint8_t *dst)
{
    int k = 0, r, c;
    for (c = K - 1; c >= 0; c--)
        for (r = 0; r < K; r++)
            dst[k++] = image[row0 + r][col0 + c];
}

static void precompute_gold(void)
{
    int n, row0, col0;
    reset_window_walk();
    for (n = 0; n < NWIN; n++) {
        next_window(&row0, &col0);
        expected_pixels(row0, col0, gold[n]);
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

static int wait_get_ready(void)
{
    unsigned long t0 = rdcycle();
    for (;;) {
        if (__win_stat_sel(10) & 3u)
            return 1;
        if (rdcycle() - t0 > GET_WAIT_CYC)
            return 0;
    }
}

static int pixels_equal(const uint8_t *got, const uint8_t *exp)
{
    int i;
    for (i = 0; i < K * K; i++)
        if (got[i] != exp[i])
            return 0;
    return 1;
}

/* Returns number of pixel-mismatched windows (0 = golden match). */
static int drain_pixel_golden(int nwin, int *got_n)
{
    int n, fails = 0;
    uint8_t exp[16], got[16], prev[16];
    int have_prev = 0;

    reset_window_walk();
    *got_n = 0;
    for (n = 0; n < nwin; n++) {
        int row0, col0, r, c, k;
        next_window(&row0, &col0);
        for (k = 0; k < 16; k++)
            exp[k] = gold[n][k];
        stall_maybe();
#ifndef WIN_DRAIN_VECTOR
        if (!wait_get_ready()) {
            piccolo_printf("STALL: no window[%d]\n", n);
            break;
        }
        __win_get(got, 1);
#else
        (void)got;
        (void)wait_get_ready;
        break;
#endif
#if defined(INJECT_DROP_WIN)
        if (n == 1)
            continue;
#endif
#if defined(INJECT_SWAP_WIN)
        if (n == 1 && have_prev) {
            uint8_t tmp[16];
            int i;
            for (i = 0; i < 16; i++)
                tmp[i] = got[i];
            for (i = 0; i < 16; i++)
                got[i] = prev[i];
            for (i = 0; i < 16; i++)
                prev[i] = tmp[i];
        } else {
            int i;
            for (i = 0; i < 16; i++)
                prev[i] = got[i];
            have_prev = 1;
        }
#else
        (void)prev;
        (void)have_prev;
#endif
#if defined(INJECT_BAD_PIXEL)
        if (n == 0)
            got[0] ^= 0x1;
#endif
        k = 0;
        (void)r;
        (void)c;
        if (!pixels_equal(got, exp)) {
            if (fails < 8) {
                piccolo_printf("win[%d] pixel FAIL r0=%d c0=%d got=", n, row0, col0);
                for (k = 0; k < K * K; k++)
                    piccolo_printf("%d ", (int)got[k]);
                piccolo_printf("exp=");
                for (k = 0; k < K * K; k++)
                    piccolo_printf("%d ", (int)exp[k]);
                piccolo_printf("\n");
            }
            fails++;
        }
        (*got_n)++;
    }
    return fails;
}

static void flush_dcache_cold(void)
{
    volatile uint32_t sink = 0;
    unsigned i;
    for (i = 0; i < sizeof(dcache_scrub); i += 64)
        sink ^= *(volatile uint32_t *)&dcache_scrub[i];
    (void)sink;
}

static int check_feed(const uint64_t *buf, int frame)
{
    unsigned puts = __win_stat_sel(6);
    unsigned nstrips = (unsigned)(NBEATS / STRIP_BEATS);
    unsigned wcnt = __win_stat_sel(10) >> 8;
    unsigned fu_xor = __win_beat_xor();
    unsigned cpu_xor = beats_checksum(buf);
    int bad = 0;
    /* sel 6 counts mkLine puts (assembled strips), not 64-bit D$ beats. */
    if (puts != nstrips) {
        piccolo_printf("FEED_FAIL frame=%d puts=%u nstrips=%u nbeats=%d\n",
                       frame, puts, nstrips, NBEATS);
        bad = 1;
    }
    if (fu_xor != cpu_xor) {
        piccolo_printf("XOR_FAIL frame=%d fu=%u cpu=%u\n", frame, fu_xor, cpu_xor);
        bad = 1;
    }
    piccolo_printf("FEED: frame=%d puts=%u wins=%u fu_xor=%u cpu_xor=%u\n",
                   frame, puts, wcnt, fu_xor, cpu_xor);
    return bad;
}

static int run_one_frame(uint64_t *this_buf, uint64_t *next_buf, int do_pack_next, int frame)
{
    unsigned long t_iss, t_ret, t0;
    int got_n = 0, pix_fail = 0, feed_fail;
    unsigned wcnt;
    unsigned lbusy, lidle, mbusy, midle;

    __win_clear_perf();
    t_iss = rdcycle();
    __win_start(this_buf, NBEATS);
    t_ret = rdcycle();
    piccolo_printf("START_OCC: frame=%d cycles=%u\n", frame, (unsigned)(t_ret - t_iss));

    if (do_pack_next)
        preprocess_beats_into(next_buf);

#ifdef WIN_DRAIN_VECTOR
    if (!wait_complete()) {
        piccolo_printf("COMPLETE_FAIL frame=%d\n", frame);
        return 1;
    }
    t0 = rdcycle();
    for (;;) {
        wcnt = __win_stat_sel(10) >> 8;
        if (wcnt >= (unsigned)NWIN && !(__win_stat_sel(10) & 1u))
            break;
        if (rdcycle() - t0 > FROZEN_MAX_CYC) {
            piccolo_printf("VEC_STALL frame=%d wins=%u\n", frame, wcnt);
            return 1;
        }
    }
    got_n = (int)wcnt;
    (void)pix_fail;
#else
#if defined(DRAIN_AFTER)
    /* Small drainQ cannot hold a frame. Pop during production into a
     * software buffer, then compare after sel 12. */
    {
        int n;
        reset_window_walk();
        for (n = 0; n < NWIN; n++) {
            stall_maybe();
            if (!wait_get_ready()) {
                piccolo_printf("STALL: no window[%d] (after-buffer)\n", n);
                break;
            }
            __win_get(saved_win[n], 1);
            got_n++;
        }
    }
    if (!wait_complete()) {
        piccolo_printf("COMPLETE_FAIL frame=%d\n", frame);
        return 1;
    }
    {
        int n, row0, col0;
        uint8_t exp[16];
        reset_window_walk();
        for (n = 0; n < got_n; n++) {
            next_window(&row0, &col0);
            expected_pixels(row0, col0, exp);
            if (!pixels_equal(saved_win[n], exp)) {
                if (pix_fail < 8)
                    piccolo_printf("win[%d] pixel FAIL (after)\n", n);
                pix_fail++;
            }
        }
    }
#else
    pix_fail = drain_pixel_golden(NWIN, &got_n);
    if (!wait_complete()) {
        piccolo_printf("COMPLETE_FAIL frame=%d after drain\n", frame);
        return 1;
    }
#endif
#endif
    feed_fail = check_feed(this_buf, frame);
    wcnt = __win_stat_sel(10) >> 8;
    lbusy = __win_stat_sel(1);
    lidle = __win_stat_sel(2);
    mbusy = __win_stat_sel(4);
    midle = __win_stat_sel(5);
    piccolo_printf("FRAME: n=%d got=%d nwin=%d pix_fail=%d win_count=%u "
                   "mkLine=%u/%u mkMerge=%u/%u sel9=%u sel10=%u\n",
                   frame, got_n, NWIN, pix_fail, wcnt,
                   lbusy, lidle, mbusy, midle,
                   __win_stat_sel(9), __win_stat_sel(10));
    if (got_n != NWIN) {
        piccolo_printf("COUNT_FAIL frame=%d got=%d nwin=%d win_count=%u\n",
                       frame, got_n, NWIN, wcnt);
        return 1;
    }
#ifdef WIN_DRAIN_VECTOR
    if (wcnt != (unsigned)NWIN)
        return 1;
    return feed_fail;
#else
    return (pix_fail || feed_fail || (wcnt != (unsigned)NWIN));
#endif
}

int main(void)
{
    int fails = 0, seq, n;
    uint64_t *buf[4];

    fill_image();
    precompute_gold();
    preprocess_beats_into(beats);
    preprocess_beats_into(beats1);
    preprocess_beats_into(beats2);
    flush_dcache_cold();

    piccolo_printf("DRAIN_BEGIN: img=%d k=%d p=%d nbeats=%d nwin=%d "
#ifdef WIN_DRAIN_VECTOR
                   "mode=vector"
#else
                   "mode=scalar"
#endif
#if defined(DRAIN_AFTER)
                   " when=after"
#else
                   " when=during"
#endif
#if defined(MODE_C4_STRESS)
                   " c4=stress"
#elif defined(MODE_C4)
                   " c4=pingpong"
#endif
                   "\n",
                   IMG, K, P, NBEATS, NWIN);

    __win_cfg(K, P, IMG);
    __win_clear_perf();

#if defined(MODE_C4) || defined(MODE_C4_STRESS)
    buf[0] = beats1;
    buf[1] = beats2;
    buf[2] = beats1;
    buf[3] = beats2;
#if defined(MODE_C4_STRESS)
    for (seq = 0; seq < C4_STRESS_N; seq++) {
        preprocess_beats_into(beats1);
        for (n = 0; n < 4; n++) {
            if (run_one_frame(buf[n], n < 3 ? buf[n + 1] : 0, n < 3, n + 1))
                fails++;
            preprocess_beats_into(beats_ref);
            {
                unsigned i;
                for (i = 0; i < NBEATS; i++) {
                    if (buf[n][i] != beats_ref[i]) {
                        piccolo_printf("TEAR seq=%d frame=%d beat[%u]\n", seq, n + 1, i);
                        fails++;
                        break;
                    }
                }
            }
            __win_cfg(K, P, IMG);
            if (fails) {
                piccolo_printf("STRESS_FAIL seq=%d frame=%d\n", seq, n + 1);
                goto done;
            }
        }
        piccolo_printf("STRESS_SEQ: seq=%d ok\n", seq);
    }
    piccolo_printf("STRESS: seqs=%d frames=%d mismatches=%d\n",
                   C4_STRESS_N, C4_STRESS_N * 4, fails);
#else
    (void)seq;
    preprocess_beats_into(beats1);
    for (n = 0; n < 3; n++) {
        if (run_one_frame(buf[n], buf[n + 1], 1, n + 1))
            fails++;
        __win_cfg(K, P, IMG);
    }
    if (run_one_frame(buf[3], 0, 0, 4))
        fails++;
    piccolo_printf("C4_ISOLATE: all frames vs software reference; fails=%d\n", fails);
#endif
#else
    (void)buf;
    (void)seq;
    (void)n;
    fails = run_one_frame(beats, 0, 0, 1);
#endif

done:
    if (fails) {
        piccolo_printf("window_poc_drain: GOLDEN FAIL fails=%d nwin=%d\n", fails, NWIN);
        piccolo_fail(fails < 200 ? fails : 200);
    }
    piccolo_printf("window_poc_drain: GOLDEN PASS %d/%d windows\n", NWIN, NWIN);
    piccolo_pass();
    return 0;
}
