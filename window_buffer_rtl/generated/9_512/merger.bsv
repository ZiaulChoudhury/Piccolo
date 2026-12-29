package merger;
// Cleaned mkMerge for K_MAX=9 P_MAX=512 D=8.
// No barrel_shift (always 0), no deep winQ, no q0/q1/qK pipeline,
// no perf counters, no pw_active, no unused config regs.

import FIFOF::*;
import SpecialFIFOs::*;
import Vector::*;
#include "params.bsvh"

typedef Bit#(D_BITS) Elem;

interface Merge;
    method Action put(Bit#(AGG_WIDTH) agg);
    method Bool   put_ready;
    method ActionValue#(Tuple2#(Vector#(P_MAX, Bit#(WIN_BITS)),
                                 Bit#(P_MAX))) get_beat;
    method Bool   get_ready;
    method Action configure(Bit#(K_BITS) rt_k, Bit#(P_BITS) rt_p,
                            Bit#(IC_BITS) ic, Bit#(P_BITS) first_lanes);
    method Action start;
    method Action clean;
    method Bool   drained;
endinterface

(* synthesize *)
module mkMerge(Merge);
    Reg#(Bit#(K_BITS))  rg_k      <- mkReg(0);
    Reg#(Bit#(P_BITS))  rg_p      <- mkReg(0);
    Reg#(Bit#(IC_BITS)) rg_ic     <- mkReg(0);
    Reg#(Bit#(P_BITS))  rg_first  <- mkReg(0);
    Reg#(Bool)          rg_started <- mkReg(False);

    Reg#(Bit#(IC_BITS)) rg_cx    <- mkReg(0);
    Reg#(Bit#(K_BITS))  rg_fill  <- mkReg(0);
    Reg#(Bool)          rg_band0 <- mkReg(True);

    // Window registers (not reset)
    Vector#(P_MAX, Reg#(Bit#(WIN_BITS))) coax <- replicateM(mkRegU);

    FIFOF#(Bit#(AGG_WIDTH)) q_in <- mkPipelineFIFOF;
    FIFOF#(Tuple2#(Vector#(P_MAX, Bit#(WIN_BITS)), Bit#(P_MAX))) outQ <- mkFIFOF;

    Reg#(Bit#(16)) fl_in  <- mkReg(0);
    Reg#(Bit#(16)) fl_out <- mkReg(0);

    Bit#(IC_BITS) last_col = rg_ic - 1;
    Bit#(K_BITS)  iter     = rg_k - 1;

    rule rl_process (rg_started && q_in.notEmpty &&
                     (rg_fill < iter || outQ.notFull));
        let agg = q_in.first; q_in.deq;
        Vector#(AGG_ELEMS, Elem) elems = unpack(agg);

        Vector#(P_MAX, Bit#(WIN_BITS)) new_coax = newVector;
        for (Integer i = 0; i < P_MAX; i = i + 1) begin
            Bit#(COL_BITS) col = 0;
            col[7:0] = pack(elems[i+0]);
            col[15:8] = pack(elems[i+1]);
            col[23:16] = pack(elems[i+2]);
            col[31:24] = pack(elems[i+3]);
            col[39:32] = pack(elems[i+4]);
            col[47:40] = pack(elems[i+5]);
            col[55:48] = pack(elems[i+6]);
            col[63:56] = pack(elems[i+7]);
            col[71:64] = pack(elems[i+8]);
            Bit#(WIN_BITS) shifted = coax[i] << fromInteger(9 * D_BITS);
            Bit#(WIN_BITS) new_win = shifted | zeroExtend(col);
            new_coax[i] = new_win;
            coax[i] <= new_win;
        end

        Bool do_emit = (rg_fill >= iter);
        Bool end_sweep = (rg_cx == last_col);

        if (do_emit) begin
            Bit#(P_MAX) vmask = 0;
            Bit#(P_BITS) lanes = rg_band0 ? rg_first : rg_p;
            for (Integer i = 0; i < P_MAX; i = i + 1)
                vmask[i] = (fromInteger(i) < lanes) ? 1 : 0;
            outQ.enq(tuple2(new_coax, vmask));
            fl_out <= fl_out + 1;
        end

        // Single write to rg_fill: reset at sweep end, increment during column fill
        if (end_sweep)
            rg_fill <= 0;
        else if (!do_emit)
            rg_fill <= rg_fill + 1;

        if (end_sweep) begin
            rg_cx <= 0;
            if (rg_band0) rg_band0 <= False;
        end
        else
            rg_cx <= rg_cx + 1;
    endrule

    method Action put(Bit#(AGG_WIDTH) agg) if (q_in.notFull);
        q_in.enq(agg);
        fl_in <= fl_in + 1;
    endmethod
    method Bool put_ready = q_in.notFull;

    method ActionValue#(Tuple2#(Vector#(P_MAX, Bit#(WIN_BITS)), Bit#(P_MAX))) get_beat;
        let v = outQ.first; outQ.deq;
        return v;
    endmethod
    method Bool get_ready = outQ.notEmpty;

    method Action configure(Bit#(K_BITS) rt_k, Bit#(P_BITS) rt_p,
                            Bit#(IC_BITS) ic, Bit#(P_BITS) first_lanes);
        rg_k     <= rt_k;
        rg_p     <= rt_p;
        rg_ic    <= ic;
        rg_first <= first_lanes;
    endmethod

    method Action start;
        rg_started <= True;
        rg_cx      <= 0;
        rg_fill    <= 0;
        rg_band0   <= True;
    endmethod

    method Action clean;
        rg_started <= False;
        rg_cx      <= 0;
        rg_fill    <= 0;
        rg_band0   <= True;
        fl_in <= 0;
        fl_out <= 0;
        q_in.clear;
        outQ.clear;
    endmethod

    method Bool drained = (fl_in == fl_out) && !q_in.notEmpty;
endmodule
endpackage
