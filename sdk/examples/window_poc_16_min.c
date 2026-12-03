/* Minimal 16x16 P=8 golden probe: 3 strips → 1 window. */
#include "piccolo.h"
#include "window_intrin.h"

#define IMG 16
#define K   3
#define P   8

static uint8_t image[IMG][IMG];
static uint32_t strip_lo[IMG];
static uint32_t strip_hi[IMG];

static void fill_image(void)
{
    int r, c;
    for (r = 0; r < IMG; r++)
        for (c = 0; c < IMG; c++)
            image[r][c] = (uint8_t)(((r + 1) * (c + 1)) % 100);
}

static void pack_col(int c, uint32_t *lo, uint32_t *hi)
{
    int i;
    *lo = 0;
    *hi = 0;
    for (i = 0; i < 4; i++)
        *lo |= ((uint32_t)image[i][c]) << (8 * i);
    for (i = 4; i < P; i++)
        *hi |= ((uint32_t)image[i][c]) << (8 * (i - 4));
}

int main(void)
{
    uint8_t win[16];
    int c, i;
    uint32_t lo, hi;

    fill_image();
    for (c = 0; c < IMG; c++)
        pack_col(c, &strip_lo[c], &strip_hi[c]);

    __win_cfg(K, P, IMG);
    /* Only first 3 columns — first window should be (0,0). */
    for (c = 0; c < 3; c++)
        __win_put_words(strip_lo[c], strip_hi[c]);

    __win_get(win, 1);
    piccolo_printf("min win0=");
    for (i = 0; i < 9; i++)
        piccolo_printf("%d ", (int)win[i]);
    piccolo_printf("\nexp=3 6 9 2 4 6 1 2 3\n");

    if (win[0] == 3 && win[1] == 6 && win[2] == 9 &&
        win[3] == 2 && win[4] == 4 && win[5] == 6 &&
        win[6] == 1 && win[7] == 2 && win[8] == 3) {
        piccolo_printf("window_poc_16_min: PASS\n");
        piccolo_pass();
    } else {
        piccolo_printf("window_poc_16_min: FAIL\n");
        piccolo_fail(3);
    }
    return 0;
}
