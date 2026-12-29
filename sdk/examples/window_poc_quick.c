/* Quick SoC check of the window buffer at full image width.
 *
 *   ./piccolo-clang -O2 -DWIN_W=2048 -DWIN_K=3 -DWIN_P=4 \
 *       examples/window_poc_quick.c -o /tmp/q.elf
 *
 * Adapted from window_poc_drain.c for P >= K, P <= 8 and K = 3. Two sweeps are
 * fed from the D$ and drained with win.get while the stream runs. Every pixel of
 * the first and last CHECK_BEATS beats of each sweep is compared; the second
 * sweep reads the overlap memory over the full width. The other windows are
 * drained and counted.
 *
 *   -DINJECT_BAD_PIXEL   corrupt one received pixel; the run must fail
 */
#include "piccolo.h"
#include "window_intrin.h"

#ifndef WIN_W
#define WIN_W 2048
#endif
#ifndef WIN_K
#define WIN_K 3
#endif
#ifndef WIN_P
#define WIN_P 4
#endif
#if WIN_P > 8 || WIN_P < WIN_K || WIN_K != 3
#error "window_poc_quick.c needs K = 3 and K <= P <= 8"
#endif

#define SWEEPS      2
#define NSTRIPS     (SWEEPS * WIN_W)
#define NCOLS       (WIN_W - WIN_K + 1)
#define FIRST_LANES (WIN_P - WIN_K + 1)
#define NWIN        ((FIRST_LANES + (SWEEPS - 1) * WIN_P) * NCOLS)
#define CHECK_BEATS 4
#define GET_TIMEOUT  100000ul
#define DONE_TIMEOUT 2000000ul

static uint64_t strips[NSTRIPS] __attribute__((aligned(8)));

static inline unsigned long rdcycle(void)
{
    unsigned long c;
    __asm__ volatile ("rdcycle %0" : "=r"(c));
    return c;
}

/* Asymmetric in row and column, as in the standalone testbench. */
static uint8_t pixel(unsigned r, unsigned c)
{
    unsigned a = (r << 4) + (r << 1) + r + (r >> 3);
    unsigned b = (c << 3) + (c << 1) + c + (c >> 5);
    return (uint8_t)(a ^ (b + (r << 2)));
}

static int wait_window(void)
{
    unsigned long t0 = rdcycle();
    while (!(__win_stat_sel(10) & 3u))
        if (rdcycle() - t0 > GET_TIMEOUT)
            return 0;
    return 1;
}

int main(void)
{
    unsigned s, c, i, lane, got = 0, compared = 0, bad = 0, timeout = 0;
    unsigned puts, beats, wins, done = 0, extra;
    unsigned long t0;

    for (s = 0; s < SWEEPS; s++)
        for (c = 0; c < WIN_W; c++) {
            uint64_t w = 0;
            for (i = 0; i < WIN_P; i++)
                w |= (uint64_t)pixel(s * WIN_P + i, c) << (8 * i);
            strips[s * WIN_W + c] = w;
        }

    __win_cfg(WIN_K, WIN_P, WIN_W);
    __win_clear_perf();
    t0 = rdcycle();
    __win_start(strips, NSTRIPS);

    for (s = 0; s < SWEEPS && !timeout; s++) {
        unsigned lanes = s ? WIN_P : FIRST_LANES;
        unsigned top = s ? FIRST_LANES + (s - 1) * WIN_P : 0;
        for (c = 0; c < NCOLS && !timeout; c++)
            for (lane = 0; lane < lanes; lane++) {
                uint8_t w[16];
                unsigned x, y, k = 0, wrong = 0;
                if (!wait_window()) {
                    timeout = 1;
                    break;
                }
                __win_get(w, 1);
                got++;
                if (c >= CHECK_BEATS && c < NCOLS - CHECK_BEATS)
                    continue;
#ifdef INJECT_BAD_PIXEL
                if (s == 1 && c == NCOLS - 1 && lane == lanes - 1)
                    w[8] ^= 1;
#endif
                for (x = 0; x < WIN_K; x++)          /* newest column first */
                    for (y = 0; y < WIN_K; y++)
                        wrong |= w[k++] != pixel(top + lane + y, c + WIN_K - 1 - x);
                compared++;
                if (wrong && bad++ < 4)
                    piccolo_printf("MISMATCH sweep=%u col=%u lane=%u\n", s, c, lane);
            }
    }

    while (!(done = __win_stream_complete()) && rdcycle() - t0 < DONE_TIMEOUT)
        ;
    puts = __win_stat_sel(6);
    beats = __win_stat_sel(7);
    wins = __win_stat_sel(10) >> 8;
    extra = __win_stat_sel(10) & 3u;
    piccolo_printf("QUICK: W=%u K=%u P=%u got=%u of %u compared=%u bad=%u\n",
                   WIN_W, WIN_K, WIN_P, got, NWIN, compared, bad);
    piccolo_printf("QUICK: strips=%u of %u beats=%u of %u wins=%u complete=%u extra=%u timeout=%u cycles=%u\n",
                   puts, NSTRIPS, beats, SWEEPS * NCOLS, wins, done, extra, timeout,
                   (unsigned)(rdcycle() - t0));
    piccolo_printf("STAT: line busy=%u idle=%u stall=%u merge busy=%u idle=%u\n",
                   __win_stat_sel(1), __win_stat_sel(2), __win_stat_sel(3),
                   __win_stat_sel(4), __win_stat_sel(5));

    if (!timeout && !bad && done && !extra && got == NWIN && wins == NWIN
        && puts == NSTRIPS && beats == SWEEPS * NCOLS
        && compared == 2 * CHECK_BEATS * (FIRST_LANES + (SWEEPS - 1) * WIN_P)) {
        piccolo_printf("window_poc_quick: GOLDEN PASS\n");
        return 0;
    }
    piccolo_printf("window_poc_quick: GOLDEN FAIL\n");
    return 1;
}
