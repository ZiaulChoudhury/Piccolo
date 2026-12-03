/* Paper-matrix golden: IMG x IMG, K, P — compare ordered window sums (stat sel 9).
 * Build with -DWIN_IMG=… -DWIN_K=… -DWIN_P=… and WINDOW_LB=lb_${IMG}x${IMG}_k${K}_p${P}
 *
 * Feed is chunked per band so UART can show progress and so the host can
 * drain sumQ while more strips are still to be issued (avoids FU back-pressure
 * deadlock during one giant blocking win.start).
 *
 * Perf: clear_perf before each band; read busy/idle after start (FU freezes
 * counters when feed goes quiet). Compare idle / N against ideal N=ceil(M/P)
 * and paced put budget NBEATS*(SHIFT+2).
 */
#include "piccolo.h"
#include "window_intrin.h"

#ifndef WIN_IMG
#define WIN_IMG 128
#endif
#ifndef WIN_K
#define WIN_K 3
#endif
#ifndef WIN_P
#define WIN_P 8
#endif
/* Stop after this many height-P bands (trend + partial golden). 0 = all. */
#ifndef WIN_MAX_BANDS
#define WIN_MAX_BANDS 3
#endif

#define IMG   WIN_IMG
#define K     WIN_K
#define P     WIN_P
#define NWIN  ((IMG - K + 1) * (IMG - K + 1))
#define NBAND (IMG / P)
#define NSTRIP (NBAND * IMG)
#define STRIP_BEATS ((P + 7) / 8)
#define NBEATS (NSTRIP * STRIP_BEATS)
#define BEATS_PER_BAND (IMG * STRIP_BEATS)
#define REPL1 (P - K + 1)
#define REPL2 P
#define RUN_BANDS ((WIN_MAX_BANDS == 0 || WIN_MAX_BANDS > NBAND) ? NBAND : WIN_MAX_BANDS)

/* Must match params.bsvh SHIFT; WindowBuffer paces puts at SHIFT+2. */
#define LB_SHIFT 10
#define PUT_GAP  (LB_SHIFT + 2)

/* Abort a spin if no sum appears for this many cycles. */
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

/* Paper host.cpp schedule: FILL then STEADY (REPL1 / REPL2). */
static uint32_t expected_sum_at(int n)
{
    int nrows = IMG - K + 1;
    int ncols = IMG - K + 1;
    int idx = 0;
    int j, r, i, row, col, sum;

    for (j = 0; j < ncols; j++) {
        for (r = 0; r < REPL1; r++) {
            if (idx == n) {
                sum = 0;
                for (row = 0; row < K; row++)
                    for (col = 0; col < K; col++)
                        sum += image[r + row][j + col];
                return (uint32_t)sum;
            }
            idx++;
        }
    }
    for (i = REPL1; i < nrows; i += REPL2) {
        for (j = 0; j < ncols; j++) {
            for (r = 0; r < REPL2; r++) {
                if (idx == n) {
                    sum = 0;
                    for (row = 0; row < K; row++)
                        for (col = 0; col < K; col++)
                            sum += image[i + r + row][j + col];
                    return (uint32_t)sum;
                }
                idx++;
            }
        }
    }
    return 0xffffffffu;
}

static void preprocess_beats(void)
{
    int band, c, i, b, idx;
    idx = 0;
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

/* Non-blocking: pop at most `limit` ready sums; return new checked count. */
static int drain_sums(int checked, int *fails, int limit)
{
    int n = 0;
    while (n < limit && checked < NWIN) {
        unsigned st = __win_stat_sel(10);
        if ((st & 1u) == 0u)
            break;
        {
            uint32_t got = __win_stat_sel(9);
            uint32_t exp = expected_sum_at(checked);
            if (got != exp) {
                if (*fails < 8)
                    piccolo_printf("sum[%d] FAIL got=%d exp=%d\n",
                                   checked, (int)got, (int)exp);
                (*fails)++;
            }
            checked++;
            n++;
        }
    }
    return checked;
}

/* Blocking pop with stall probe. */
static uint32_t pop_sum_wait(int idx)
{
    unsigned long t0 = rdcycle();
    unsigned long last = t0;
    unsigned st;
    for (;;) {
        st = __win_stat_sel(10);
        if (st & 1u)
            return __win_stat_sel(9);
        {
            unsigned long now = rdcycle();
            if (now - last > 200000ul) {
                piccolo_printf("probe: wait sum[%d] cy=%d st=0x%x wins=%d\n",
                               idx, (int)(now - t0), (int)st, (int)(st >> 8));
                last = now;
            }
            if (now - t0 > STALL_CYCLES) {
                piccolo_printf("STALL: no sum[%d] after %d cy st=0x%x\n",
                               idx, (int)(now - t0), (int)st);
                piccolo_fail(10);
            }
        }
    }
}

/* Ideal FU cycles at peak P windows/cy. */
static unsigned n_ideal_for(unsigned wins)
{
    return (wins + (unsigned)P - 1u) / (unsigned)P;
}

static void log_idle_check(const char *tag, unsigned wins,
                           unsigned lbusy, unsigned lidle, unsigned lputs,
                           unsigned midle, unsigned mwins,
                           unsigned feed_cy, unsigned n_pace, unsigned exp_puts)
{
    unsigned N = lbusy + lidle;
    unsigned n_ideal = n_ideal_for(wins);
    unsigned idle_pct = N ? (lidle * 100u) / N : 0;
    unsigned eff_x10 = N ? (wins * 1000u) / (N * (unsigned)P) : 0;
    /* dstart is D$-bound: high line idle is expected. "Inline" means:
     *  - put count matches strips issued
     *  - FU N tracks host feed_cy (not runaway idle after freeze)
     *  - N is at least the paced put floor (SHIFT+2 per beat)
     */
    int puts_ok = (lputs == exp_puts);
    int n_tracks = (feed_cy == 0) ||
                   (N >= feed_cy / 2u && N <= feed_cy * 2u + 64u);
    int pace_ok = (N >= n_pace / 2u);
    int idle_ok = puts_ok && n_tracks && pace_ok;

    piccolo_printf("%s: feed_cy=%d lbusy=%d lidle=%d lputs=%d/%d N=%d midle=%d mwins=%d\n",
                   tag, (int)feed_cy, (int)lbusy, (int)lidle, (int)lputs,
                   (int)exp_puts, (int)N, (int)midle, (int)mwins);
    piccolo_printf("%s: wins=%d N_ideal=%d N_pace=%d idle_pct=%d eff=%d.%d%% %s\n",
                   tag, (int)wins, (int)n_ideal, (int)n_pace, (int)idle_pct,
                   (int)(eff_x10 / 10), (int)(eff_x10 % 10),
                   idle_ok ? "IDLE_OK" : "IDLE_HIGH");
}

int main(void)
{
    int band, checked, fails, prev_checked, run_bands;
    unsigned long t0, t1, tb0, tb1;
    unsigned st;
    unsigned lbusy, lidle, lputs, midle, mwins;
    unsigned tot_busy = 0, tot_idle = 0, tot_puts = 0, tot_midle = 0, tot_mwins = 0;
    unsigned tot_feed_cy = 0;
    unsigned band_wins, n_pace_band, n_pace_run;
    unsigned hist_idle[8], hist_feed[8], hist_wins[8], hist_n[8];
    unsigned nb_hist = 0;

    fill_image();
    preprocess_beats();

    run_bands = RUN_BANDS;
    n_pace_band = (unsigned)BEATS_PER_BAND * (unsigned)PUT_GAP;
    n_pace_run = (unsigned)run_bands * n_pace_band;

    piccolo_printf("matrix: %dx%d K=%d P=%d WIN=%d run_bands=%d/%d\n",
                   IMG, IMG, K, P, K * K, run_bands, NBAND);
    piccolo_printf("expect: N_ideal_full=%d N_pace_run=%d PUT_GAP=%d\n",
                   (int)n_ideal_for(NWIN), (int)n_pace_run, PUT_GAP);

    t0 = rdcycle();
    __win_cfg(K, P, IMG);
    piccolo_printf("probe: cfg done cy=%d\n", (int)(rdcycle() - t0));

    checked = 0;
    fails = 0;

    for (band = 0; band < run_bands; band++) {
        prev_checked = checked;

        /* Fresh FU counters for this band only (exclude host drain / UART). */
        __win_clear_perf();
        tb0 = rdcycle();
        piccolo_printf("probe: band %d/%d start beats=%d off=%d\n",
                       band, run_bands, BEATS_PER_BAND, band * BEATS_PER_BAND);
        __win_start(&beats[band * BEATS_PER_BAND], BEATS_PER_BAND);
        tb1 = rdcycle();

        lbusy = __win_stat_sel(1);
        lidle = __win_stat_sel(2);
        lputs = __win_stat_sel(6);
        midle = __win_stat_sel(5);
        mwins = __win_stat_sel(7);

        tot_busy += lbusy;
        tot_idle += lidle;
        tot_puts += lputs;
        tot_midle += midle;
        tot_mwins += mwins;
        tot_feed_cy += (unsigned)(tb1 - tb0);

        checked = drain_sums(checked, &fails, NWIN);
        band_wins = (unsigned)(checked - prev_checked);
        st = __win_stat_sel(10);

        if (nb_hist < 8) {
            hist_idle[nb_hist] = lidle;
            hist_feed[nb_hist] = (unsigned)(tb1 - tb0);
            hist_wins[nb_hist] = band_wins;
            hist_n[nb_hist] = lbusy + lidle;
            nb_hist++;
        }

        piccolo_printf("probe: band %d done feed_cy=%d checked=%d fails=%d st=0x%x\n",
                       band, (int)(tb1 - tb0), checked, fails, (int)st);
        log_idle_check("band", band_wins, lbusy, lidle, lputs, midle, mwins,
                       (unsigned)(tb1 - tb0), n_pace_band,
                       (unsigned)BEATS_PER_BAND);
    }

    /* Partial run: only golden-check windows already produced (no full drain). */
    piccolo_printf("probe: stop after %d bands; partial golden checked=%d fails=%d\n",
                   run_bands, checked, fails);

    t1 = rdcycle();
    st = __win_stat_sel(10);
    piccolo_printf("done total_host_cy=%d wins_hw=%d fails=%d st=0x%x\n",
                   (int)(t1 - t0), (int)(st >> 8), fails, (int)st);
    log_idle_check("PARTIAL", (unsigned)checked, tot_busy, tot_idle, tot_puts,
                   tot_midle, tot_mwins, tot_feed_cy, n_pace_run,
                   (unsigned)run_bands * (unsigned)BEATS_PER_BAND);

    /* Trend vs IMG strips/band (=IMG), P, KxK window. */
    piccolo_printf("trend: IMG=%d K=%d P=%d WIN=%d strips/band=%d\n",
                   IMG, K, P, K * K, IMG);
    for (band = 0; band < (int)nb_hist; band++) {
        unsigned idle_pct = hist_n[band] ? (hist_idle[band] * 100u) / hist_n[band] : 0;
        piccolo_printf("trend: band%d feed=%d lidle=%d N=%d wins=%d idle_pct=%d cy/put=%d\n",
                       band, (int)hist_feed[band], (int)hist_idle[band],
                       (int)hist_n[band], (int)hist_wins[band], (int)idle_pct,
                       BEATS_PER_BAND ? (int)(hist_feed[band] / BEATS_PER_BAND) : 0);
    }

    if (fails) {
        piccolo_printf("window_poc_matrix: GOLDEN FAIL\n");
        piccolo_fail(fails < 200 ? fails : 200);
    }

    piccolo_printf("window_poc_matrix: PARTIAL GOLDEN PASS (%d bands, %d wins)\n",
                   run_bands, checked);
    piccolo_pass();
    return 0;
}
