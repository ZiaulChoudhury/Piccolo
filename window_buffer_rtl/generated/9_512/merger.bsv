package merger;
// mkMerge for K_MAX=9 P_MAX=512 D=8.  Configurable mode.

import FIFOF::*;
import SpecialFIFOs::*;
import Vector::*;
#include "params.bsvh"

typedef Bit#(D_BITS) Elem;

interface Merge;
    method Action put(Bit#(AGG_WIDTH) agg, Bit#(P_BITS) nvalid);
    method Bool   put_ready;
    method ActionValue#(Tuple3#(Vector#(P_MAX, Bit#(WIN_BITS)),
                                 Bit#(P_MAX),
                                 Bit#(P_BITS))) get_beat;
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

    // Window registers (not reset — datapath)
    Vector#(P_MAX, Reg#(Bit#(WIN_BITS))) coax <- replicateM(mkRegU);

    // Input pipeline FIFO (depth-1 for II=1)
    FIFOF#(Tuple2#(Bit#(AGG_WIDTH), Bit#(P_BITS))) q_in <- mkPipelineFIFOF;

    // Output pipeline register (depth-1 for II=1)
    // Stores vmask, nvalid, and a snapshot of the window registers.
    FIFOF#(Tuple3#(Vector#(P_MAX, Bit#(WIN_BITS)), Bit#(P_MAX), Bit#(P_BITS))) outQ <- mkPipelineFIFOF;

    Bit#(IC_BITS) last_col = rg_ic - 1;
    Bit#(K_BITS)  iter     = rg_k - 1;

    // Column shift in bits: K * D (runtime)
    Bit#(SH_BITS) col_shift = zeroExtend(rg_k) * fromInteger(D_BITS);

    rule rl_process (rg_started && q_in.notEmpty &&
                     (rg_fill < iter || outQ.notFull));
        match {.agg, .nv} = q_in.first; q_in.deq;
        Vector#(AGG_ELEMS, Elem) elems = unpack(agg);

        // Build new window values for all lanes
        Vector#(P_MAX, Bit#(WIN_BITS)) new_coax = newVector;
        for (Integer i = 0; i < P_MAX; i = i + 1) begin
            Vector#(K_MAX, Bit#(D_BITS)) col_v = replicate(0);
            col_v[0] = (fromInteger(0) < rg_k) ? pack(elems[i+0]) : 0;
            col_v[1] = (fromInteger(1) < rg_k) ? pack(elems[i+1]) : 0;
            col_v[2] = (fromInteger(2) < rg_k) ? pack(elems[i+2]) : 0;
            col_v[3] = (fromInteger(3) < rg_k) ? pack(elems[i+3]) : 0;
            col_v[4] = (fromInteger(4) < rg_k) ? pack(elems[i+4]) : 0;
            col_v[5] = (fromInteger(5) < rg_k) ? pack(elems[i+5]) : 0;
            col_v[6] = (fromInteger(6) < rg_k) ? pack(elems[i+6]) : 0;
            col_v[7] = (fromInteger(7) < rg_k) ? pack(elems[i+7]) : 0;
            col_v[8] = (fromInteger(8) < rg_k) ? pack(elems[i+8]) : 0;
            Bit#(COL_BITS) col = pack(col_v);

            Bit#(WIN_BITS) shifted = coax[i] << col_shift;
            Bit#(WIN_BITS) new_win = shifted | zeroExtend(col);
            new_coax[i] = new_win;
            coax[i] <= new_win;
        end

        Bool do_emit = (rg_fill >= iter);
        Bool end_sweep = (rg_cx == last_col);

        if (do_emit) begin
            Bit#(P_MAX) vmask = 0;
            Bit#(P_BITS) lanes = rg_band0 ? rg_first : rg_p;
            for (Integer i = 0; i < P_MAX; i = i + 1) begin
                Bool geom_ok = (fromInteger(i) < lanes);
                Bool partial_ok = (fromInteger(i) < nv);
                vmask[i] = pack(geom_ok && partial_ok);
            end
            outQ.enq(tuple3(new_coax, vmask, nv));
        end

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

    method Action put(Bit#(AGG_WIDTH) agg, Bit#(P_BITS) nvalid) if (q_in.notFull);
        q_in.enq(tuple2(agg, nvalid));
    endmethod
    method Bool put_ready = q_in.notFull;

    method ActionValue#(Tuple3#(Vector#(P_MAX, Bit#(WIN_BITS)),
                                 Bit#(P_MAX), Bit#(P_BITS))) get_beat if (outQ.notEmpty);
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
        rg_started    <= True;
        rg_cx         <= 0;
        rg_fill       <= 0;
        rg_band0      <= True;
        q_in.clear;
        outQ.clear;
    endmethod

    method Action clean;
        rg_started    <= False;
        rg_cx         <= 0;
        rg_fill       <= 0;
        rg_band0      <= True;
        q_in.clear;
        outQ.clear;
    endmethod

    method Bool drained = !q_in.notEmpty && !outQ.notEmpty;
endmodule
endpackage
