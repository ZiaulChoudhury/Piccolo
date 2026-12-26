/* 9-lane Window-Vector FU — custom-1 (0x2B) R-type .insn helpers.
 *
 *   f3=0 vwin.load vd          f7[1:0]=vd
 *   f3=1 vwin.set  vd, rs1, ln f7[1:0]=vd, f7[5:2]=lane
 *   f3=2 vwin.dot  rd, vs1,vs2 f7[1:0]=vs1, f7[3:2]=vs2
 *   f3=3 vwin.red  rd, vs1, op f7[1:0]=vs1, f7[4:2]=op (0=SUM 1=MIN 2=MAX 3=MED)
 *   f3=4 vwin.cmp  rd, vs1, ln f7[1:0]=vs1, f7[5:2]=lane
 *   f3=5 vwin.getlane rd, vs1, ln f7[1:0]=vs1, f7[5:2]=lane
 */
#ifndef WINDOW_VEC_INTRIN_H
#define WINDOW_VEC_INTRIN_H

#include <stdint.h>

#define VWIN_RED_SUM 0
#define VWIN_RED_MIN 1
#define VWIN_RED_MAX 2
#define VWIN_RED_MED 3

static inline void __vwin_load(int vd)
{
    switch (vd & 3) {
    case 0: __asm__ volatile (".insn r 0x2B, 0, 0, x0, x0, x0" ::: "memory"); break;
    case 1: __asm__ volatile (".insn r 0x2B, 0, 1, x0, x0, x0" ::: "memory"); break;
    case 2: __asm__ volatile (".insn r 0x2B, 0, 2, x0, x0, x0" ::: "memory"); break;
    default: __asm__ volatile (".insn r 0x2B, 0, 3, x0, x0, x0" ::: "memory"); break;
    }
}

static inline void __vwin_set(int vd, int lane, int val)
{
    unsigned f7 = (unsigned)(((lane & 15) << 2) | (vd & 3));
    switch (f7) {
#define VSET(F) case F: __asm__ volatile (".insn r 0x2B, 1, " #F ", x0, %0, x0" :: "r"(val) : "memory"); break
    VSET(0);  VSET(1);  VSET(2);  VSET(3);
    VSET(4);  VSET(5);  VSET(6);  VSET(7);
    VSET(8);  VSET(9);  VSET(10); VSET(11);
    VSET(12); VSET(13); VSET(14); VSET(15);
    VSET(16); VSET(17); VSET(18); VSET(19);
    VSET(20); VSET(21); VSET(22); VSET(23);
    VSET(24); VSET(25); VSET(26); VSET(27);
    VSET(28); VSET(29); VSET(30); VSET(31);
    VSET(32); VSET(33); VSET(34); VSET(35);
#undef VSET
    default: break;
    }
}

static inline int __vwin_dot(int vs1, int vs2)
{
    int rd;
    unsigned f7 = (unsigned)(((vs2 & 3) << 2) | (vs1 & 3));
    switch (f7) {
#define VDOT(F) case F: __asm__ volatile (".insn r 0x2B, 2, " #F ", %0, x0, x0" : "=r"(rd)); break
    VDOT(0);  VDOT(1);  VDOT(2);  VDOT(3);
    VDOT(4);  VDOT(5);  VDOT(6);  VDOT(7);
    VDOT(8);  VDOT(9);  VDOT(10); VDOT(11);
    VDOT(12); VDOT(13); VDOT(14); VDOT(15);
#undef VDOT
    default: rd = 0; break;
    }
    return rd;
}

static inline int __vwin_red(int vs1, int op)
{
    int rd;
    unsigned f7 = (unsigned)(((op & 7) << 2) | (vs1 & 3));
    switch (f7) {
#define VRED(F) case F: __asm__ volatile (".insn r 0x2B, 3, " #F ", %0, x0, x0" : "=r"(rd)); break
    VRED(0);  VRED(1);  VRED(2);  VRED(3);
    VRED(4);  VRED(5);  VRED(6);  VRED(7);
    VRED(8);  VRED(9);  VRED(10); VRED(11);
    VRED(12); VRED(13); VRED(14); VRED(15);
#undef VRED
    default: rd = 0; break;
    }
    return rd;
}

static inline int __vwin_red_med(int vs1)
{
    return __vwin_red(vs1, VWIN_RED_MED);
}

static inline unsigned __vwin_cmp(int vs1, int lane)
{
    unsigned rd;
    unsigned f7 = (unsigned)(((lane & 15) << 2) | (vs1 & 3));
    switch (f7) {
#define VCMP(F) case F: __asm__ volatile (".insn r 0x2B, 4, " #F ", %0, x0, x0" : "=r"(rd)); break
    VCMP(0);  VCMP(1);  VCMP(2);  VCMP(3);
    VCMP(4);  VCMP(5);  VCMP(6);  VCMP(7);
    VCMP(8);  VCMP(9);  VCMP(10); VCMP(11);
    VCMP(12); VCMP(13); VCMP(14); VCMP(15);
    VCMP(16); VCMP(17); VCMP(18); VCMP(19);
    VCMP(20); VCMP(21); VCMP(22); VCMP(23);
    VCMP(24); VCMP(25); VCMP(26); VCMP(27);
    VCMP(28); VCMP(29); VCMP(30); VCMP(31);
    VCMP(32); VCMP(33); VCMP(34); VCMP(35);
#undef VCMP
    default: rd = 0; break;
    }
    return rd;
}

static inline int __vwin_getlane(int vs1, int lane)
{
    int rd;
    unsigned f7 = (unsigned)(((lane & 15) << 2) | (vs1 & 3));
    switch (f7) {
#define VGL(F) case F: __asm__ volatile (".insn r 0x2B, 5, " #F ", %0, x0, x0" : "=r"(rd)); break
    VGL(0);  VGL(1);  VGL(2);  VGL(3);
    VGL(4);  VGL(5);  VGL(6);  VGL(7);
    VGL(8);  VGL(9);  VGL(10); VGL(11);
    VGL(12); VGL(13); VGL(14); VGL(15);
    VGL(16); VGL(17); VGL(18); VGL(19);
    VGL(20); VGL(21); VGL(22); VGL(23);
    VGL(24); VGL(25); VGL(26); VGL(27);
    VGL(28); VGL(29); VGL(30); VGL(31);
    VGL(32); VGL(33); VGL(34); VGL(35);
#undef VGL
    default: rd = 0; break;
    }
    return rd;
}

#endif /* WINDOW_VEC_INTRIN_H */
