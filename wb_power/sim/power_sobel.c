/* 3x3 Sobel for activity-based power. Build with -O3.
 * Default: windows come from the reconfigurable window buffer (P = 16).
 * -DSW:    the same kernel in software, for the stock core. */
#include "piccolo.h"
#include "window_intrin.h"

#ifndef W
#define W 64
#endif
#ifndef H
#define H 32
#endif
#define K 3
#define P 16
#define S (H / P)
#define NR (H - K + 1)
#define NC (W - K + 1)
#define NWIN (NR * NC)

/* One 32-byte memory word of its own; the testbench watches word 0. */
volatile uint32_t power_marker[8] __attribute__((aligned(32)));
static uint8_t image[H][W];
static uint8_t out[NR][NC];
#ifndef SW
static uint64_t strips[2 * W * S] __attribute__((aligned(8)));
#endif

static inline unsigned long rdcycle(void)
{
    unsigned long c;
    __asm__ volatile ("rdcycle %0" : "=r"(c) :: "memory");
    return c;
}

static inline void mark(uint32_t v)
{
    __asm__ volatile ("" ::: "memory");
    power_marker[0] = v;
    __asm__ volatile ("" ::: "memory");
}

static inline int iabs(int x) { return x < 0 ? -x : x; }

/* Same function as in sdk/examples/window_poc_gen_kernels.c. */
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

#ifdef SW
/* Same loop as OPT_LOOP in sdk/examples/window_poc_gen_kernels.c. */
static void __attribute__((noinline)) kernel(void)
{
    for (int r = 0; r < NR; r++) {
        uint8_t a0 = image[r][0], a1 = image[r + 1][0], a2 = image[r + 2][0];
        uint8_t b0 = image[r][1], b1 = image[r + 1][1], b2 = image[r + 2][1];
        uint8_t c0 = image[r][2], c1 = image[r + 1][2], c2 = image[r + 2][2];
        out[r][0] = k_sobel(a0, b0, c0, a1, b1, c1, a2, b2, c2);
        for (int c = 1; c < NC; c++) {
            a0 = b0; a1 = b1; a2 = b2;
            b0 = c0; b1 = c1; b2 = c2;
            c0 = image[r][c + 2];
            c1 = image[r + 1][c + 2];
            c2 = image[r + 2][c + 2];
            out[r][c] = k_sobel(a0, b0, c0, a1, b1, c1, a2, b2, c2);
        }
    }
}
#else
static void pack(void)
{
    for (int s = 0; s < S; s++)
        for (int c = 0; c < W; c++)
            for (int h = 0; h < 2; h++) {
                uint64_t v = 0;
                for (int i = 0; i < 8; i++)
                    v |= (uint64_t)image[s * P + 8 * h + i][c] << (8 * i);
                strips[2 * (s * W + c) + h] = v;
            }
}

/* win.get waits in hardware until a window is ready. Byte order:
 * w0: p02 p12 p22 p01   w1: p11 p21 p00 p10   w2: p20 */
static void __attribute__((noinline)) kernel(void)
{
    __win_start(strips, 2 * W * S);
    for (int s = 0; s < S; s++) {
        int lanes = s ? P : P - K + 1;
        int top = s ? s * P - K + 1 : 0;
        for (int c = 0; c < NC; c++)
            for (int l = 0; l < lanes; l++) {
                uint32_t w0 = __win_get_chunk();
                uint32_t w1 = __win_get_chunk();
                uint32_t w2 = __win_get_chunk();
                out[top + l][c] = k_sobel(
                    (uint8_t)(w1 >> 16), (uint8_t)(w0 >> 24), (uint8_t)w0,
                    (uint8_t)(w1 >> 24), (uint8_t)w1,         (uint8_t)(w0 >> 8),
                    (uint8_t)w2,         (uint8_t)(w1 >> 8),  (uint8_t)(w0 >> 16));
            }
    }
}
#endif

int main(void)
{
    unsigned sum = 0;
    for (int r = 0; r < H; r++)
        for (int c = 0; c < W; c++)
            image[r][c] = (uint8_t)(((r + 1) * (c + 1)) % 100);
#ifndef SW
    __win_cfg_kw(K, W);
    pack();
#endif
    mark(0x50575231);
    unsigned long t0 = rdcycle();
    kernel();
    unsigned long t1 = rdcycle();
    mark(0x50575232);

    for (int r = 0; r < NR; r++)
        for (int c = 0; c < NC; c++)
            sum = sum * 31u + out[r][c];
    int ok = sum == EXPECT;
    piccolo_printf("\nPOWER %s W=%d H=%d windows=%d checksum=%u cycles=%u\n",
                   ok ? "PASS" : "FAIL", W, H, NWIN, sum, (unsigned)(t1 - t0));
    return ok ? 0 : 1;
}
