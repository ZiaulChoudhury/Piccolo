/* Window buffer with K and W changed at runtime (P = 16), inside Piccolo.
 *
 *   ./piccolo-clang -O2 examples/window_poc_reconf.c -o /tmp/reconf.elf
 *
 * Runs the frames of the table below in one program, without a reset between
 * them. For each frame: win.cfg, win.start, and win.get while the stream runs.
 * Every frame has its own pixels, so rows left over from an earlier frame are
 * noticed. The expected window comes from the image, K and W alone.
 *
 *   -DINJECT_BAD_PIXEL   corrupt one received pixel; the run must fail
 *   -DONE_K=9 -DONE_W=2048 -DONE_S=2
 *                        a single frame instead of the table
 *   -DFIXED              with ONE_K/ONE_W: a buffer built for that K and W,
 *                        started with the old win.cfg without operands
 */
#include "piccolo.h"
#include "window_intrin.h"

#define P 16
#define GET_TIMEOUT  200000ul
#define DONE_TIMEOUT 200000ul

struct frame {
    uint8_t  how;        /* CFG_KW: win.cfg k, w. CFG_OLD: win.cfg x0, x0 */
    uint32_t k, w;       /* operands */
    uint16_t K, W;       /* what the buffer must use */
    uint8_t  sweeps;
    uint8_t  ends;       /* 0: compare every window. n: first and last n beats of a sweep */
};
enum { CFG_KW, CFG_OLD };

static const struct frame frames[] = {
#ifdef ONE_K
#ifdef FIXED
    { CFG_OLD, 0, 0, ONE_K, ONE_W, ONE_S, 2 },
#else
    { CFG_KW, ONE_K, ONE_W, ONE_K, ONE_W, ONE_S, 2 },
#endif
#else
    { CFG_OLD, 0,    0, 3, 2048, 1, 2 },        /* reset values */
    { CFG_KW,  3,  128, 3,  128, 2, 2 },
    { CFG_KW,  9,  100, 9,  100, 2, 2 },
    { CFG_KW,  5,   64, 5,   64, 3, 0 },
    { CFG_KW,  7,   20, 7,   20, 3, 0 },
    { CFG_KW,  3,   16, 3,   16, 3, 0 },
    { CFG_KW,  9,   16, 9,   16, 3, 0 },
    { CFG_KW,  3,    4, 3,    4, 2, 0 },        /* smallest W */
    { CFG_KW,  9,   10, 9,   10, 2, 0 },
    { CFG_KW,  5,   40, 5,   40, 2, 0 },
    /* Invalid settings: K = 5, W = 40 must stay. */
    { CFG_KW,  4,          64, 5, 40, 2, 0 },   /* K */
    { CFG_KW,  7,           4, 5, 40, 2, 0 },   /* W */
    { CFG_KW,  9,        4096, 5, 40, 2, 0 },   /* W */
    { CFG_OLD, 0,           0, 5, 40, 2, 0 },   /* the old intrinsic */
    { CFG_KW,  9,           9, 5, 40, 2, 0 },   /* W = K */
    { CFG_KW,  7,        2049, 5, 40, 2, 0 },   /* W_max + 1 */
    { CFG_KW,  0x10007u,   64, 5, 40, 2, 0 },   /* K = 7 in the low bits only */
    { CFG_KW,  7, 0x10040u,    5, 40, 2, 0 },   /* W = 64 in the low bits only */
    { CFG_KW,  7,          33, 7, 33, 2, 0 },   /* and valid again */
#endif
};
#define NFRAMES (sizeof frames / sizeof frames[0])
#ifdef ONE_K
#define MAX_STRIPS (ONE_W * ONE_S)
#else
#define MAX_STRIPS 2048
#endif

static uint64_t strips[MAX_STRIPS * 2] __attribute__((aligned(8)));

static inline unsigned long rdcycle(void)
{
    unsigned long c;
    __asm__ volatile ("rdcycle %0" : "=r"(c));
    return c;
}

/* Asymmetric in row and column, and different for every frame. */
static uint8_t pixel(unsigned f, unsigned r, unsigned c)
{
    unsigned a, b;
    r += 37 * f;
    a = (r << 4) + (r << 1) + r + (r >> 3);
    b = (c << 3) + (c << 1) + c + (c >> 5);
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

static int run(unsigned f)
{
    const struct frame *fr = &frames[f];
    unsigned K = fr->K, W = fr->W, S = fr->sweeps, cols = W - K + 1, chunks = (K * K + 3) / 4;
    unsigned nwin = (P - K + 1 + (S - 1) * P) * cols;
    unsigned s, c, i, lane, got = 0, compared = 0, bad = 0, timeout = 0, done;
    unsigned puts, beats, wins, extra, ok;
    unsigned long t0;

    for (s = 0; s < S; s++)                     /* lowest byte = top row */
        for (c = 0; c < W; c++) {
            uint64_t lo = 0, hi = 0;
            for (i = 0; i < 8; i++) {
                lo |= (uint64_t)pixel(f, s * P + i, c) << (8 * i);
                hi |= (uint64_t)pixel(f, s * P + 8 + i, c) << (8 * i);
            }
            strips[2 * (s * W + c)] = lo;
            strips[2 * (s * W + c) + 1] = hi;
        }

    if (fr->how == CFG_KW)
        __win_cfg_kw(fr->k, fr->w);
    else
        __win_cfg(0, 0, 0);
    __win_start(strips, 2 * W * S);

    for (s = 0; s < S && !timeout; s++) {
        unsigned lanes = s ? P : P - K + 1;
        unsigned top = s ? s * P - K + 1 : 0;   /* image row of lane 0 */
        for (c = 0; c < cols && !timeout; c++)
            for (lane = 0; lane < lanes; lane++) {
                uint32_t w[21];
                const uint8_t *b = (const uint8_t *)w;
                unsigned x, y, k = 0, wrong = 0;
                if (!wait_window()) {
                    timeout = 1;
                    break;
                }
                for (i = 0; i < chunks; i++)
                    w[i] = __win_get_chunk();
                got++;
                if (fr->ends && c >= fr->ends && c < cols - fr->ends)
                    continue;
#ifdef INJECT_BAD_PIXEL
                if (f == NFRAMES - 1 && s == S - 1 && c == cols - 1 && lane == P - 1)
                    ((uint8_t *)w)[K * K - 1] ^= 1;
#endif
                for (x = 0; x < K; x++)          /* newest column first */
                    for (y = 0; y < K; y++)
                        wrong |= b[k++] != pixel(f, top + lane + y, c + K - 1 - x);
                for (; k < 4 * chunks; k++)      /* rest of the last chunk */
                    wrong |= b[k];
                compared++;
                if (wrong && bad++ < 4)
                    piccolo_printf("MISMATCH frame=%u sweep=%u col=%u lane=%u\n", f, s, c, lane);
            }
    }

    t0 = rdcycle();
    while (!(done = __win_stream_complete()) && rdcycle() - t0 < DONE_TIMEOUT)
        ;
    for (i = 0; i < 50; i++)                    /* time for a window too many */
        __asm__ volatile ("nop");
    puts = __win_stat_sel(6);
    beats = __win_stat_sel(7);
    wins = __win_stat_sel(10) >> 8;
    extra = __win_stat_sel(10) & 3u;
    ok = !timeout && !bad && done && !extra && got == nwin && wins == nwin
         && puts == W * S && beats == S * cols
         && compared == (fr->ends ? nwin / cols * 2 * fr->ends : nwin);
    piccolo_printf("FRAME %u: %s %u,%u -> K=%u W=%u sweeps=%u windows=%u/%u compared=%u bad=%u\n",
                   f, fr->how == CFG_KW ? "cfg" : "old cfg", fr->k, fr->w, K, W, S, got, nwin,
                   compared, bad);
    piccolo_printf("FRAME %u: strips=%u/%u beats=%u/%u counted=%u complete=%u extra=%u timeout=%u %s\n",
                   f, puts, W * S, beats, S * cols, wins, done, extra, timeout, ok ? "ok" : "WRONG");
    return ok && !timeout;
}

int main(void)
{
    unsigned f, good = 0;
    for (f = 0; f < NFRAMES; f++) {
        if (!run(f))
            break;
        good++;
    }
    piccolo_printf("%u of %u frames correct\n", good, (unsigned)NFRAMES);
    if (good == NFRAMES) {
        piccolo_printf("RECONF PASS\n");
        return 0;
    }
    piccolo_printf("RECONF FAIL\n");
    return 1;
}
