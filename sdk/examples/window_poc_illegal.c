/* Gate 9: removed win.* funct3 values must trap as illegal instruction. */
#include "piccolo.h"

static volatile unsigned g_mcause;
static volatile unsigned g_trapped;

void __attribute__((interrupt("machine"))) trap_handler(void)
{
    unsigned c, epc;
    __asm__ volatile ("csrr %0, mcause" : "=r"(c));
    __asm__ volatile ("csrr %0, mepc" : "=r"(epc));
    g_mcause = c;
    g_trapped = 1;
    epc += 4;
    __asm__ volatile ("csrw mepc, %0" :: "r"(epc));
}

static int try_f3(unsigned f3, const char *name)
{
    unsigned handler = (unsigned)&trap_handler;
    g_trapped = 0;
    g_mcause = 0;
    __asm__ volatile ("csrw mtvec, %0" :: "r"(handler) : "memory");
    if (f3 == 1)
        __asm__ volatile (".insn r 0x0B, 1, 0, x0, x0, x0" ::: "memory");
    else if (f3 == 4)
        __asm__ volatile (".insn r 0x0B, 4, 0, x0, x0, x0" ::: "memory");
    else if (f3 == 6)
        __asm__ volatile (".insn r 0x0B, 6, 0, x0, x0, x0" ::: "memory");
    else
        __asm__ volatile (".insn r 0x0B, 7, 0, x0, x0, x0" ::: "memory");
    if (!g_trapped || (g_mcause & 0x1fu) != 2u) {
        piccolo_printf("ILLEGAL_FAIL %s f3=%u trapped=%u mcause=%u\n",
                       name, f3, g_trapped, g_mcause);
        return 1;
    }
    piccolo_printf("ILLEGAL_OK %s f3=%u mcause=%u\n", name, f3, g_mcause);
    return 0;
}

int main(void)
{
    int fails = 0;
    fails += try_f3(1, "win.put");
    fails += try_f3(4, "win.putptr");
    fails += try_f3(6, "win.preload");
    fails += try_f3(7, "win.lstart");
    if (fails) {
        piccolo_printf("window_poc_illegal: FAIL\n");
        piccolo_fail(fails);
    }
    piccolo_printf("window_poc_illegal: PASS\n");
    piccolo_pass();
    return 0;
}
