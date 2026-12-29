package Core;
// mkCore: joins mkLine and mkMerge.  Configurable mode.

import Vector::*;
import linebuffer::*;
import merger::*;
#include "params.bsvh"

interface Core;
    method Action put(Bit#(IN_WIDTH) strip, Bit#(P_BITS) nvalid);
    method Bool   put_ready;
    method ActionValue#(Tuple3#(Vector#(P_MAX, Bit#(WIN_BITS)),
                                 Bit#(P_MAX), Bit#(P_BITS))) get_beat;
    method Bool   get_ready;
    method Action configure(Bit#(K_BITS) rt_k, Bit#(P_BITS) rt_p, Bit#(IC_BITS) ic);
    method Action start;
    method Action clean;
    method Bool   drained;
endinterface

(* synthesize *)
module mkCore(Core);
    (* hide *)
    Line  ln <- mkLine;
    (* hide *)
    Merge mg <- mkMerge;

    rule rl_link;
        let v <- ln.get;
        match {.agg, .nv} = v;
        mg.put(agg, nv);
    endrule

    method Action put(Bit#(IN_WIDTH) strip, Bit#(P_BITS) nvalid);
        ln.put(strip, nvalid);
    endmethod
    method Bool put_ready = ln.put_ready;

    method ActionValue#(Tuple3#(Vector#(P_MAX, Bit#(WIN_BITS)),
                                 Bit#(P_MAX), Bit#(P_BITS))) get_beat;
        let v <- mg.get_beat;
        return v;
    endmethod
    method Bool get_ready = mg.get_ready;

    method Action configure(Bit#(K_BITS) rt_k, Bit#(P_BITS) rt_p, Bit#(IC_BITS) ic);
        ln.configure(ic, rt_k, rt_p);
        Bit#(16) p_w = zeroExtend(rt_p);
        Bit#(16) k_w = zeroExtend(rt_k);
        Bit#(16) km1 = k_w - 1;
        // For P >= K: first = P - K + 1
        // For P < K: first = P - (F*P - (K-1)) where F = ceil((K-1)/P)
        //           = P - ((ceil((K-1)/P)*P - (K-1)))
        //           = K - 1 - (F-1)*P
        Bit#(16) f_w = (k_w > p_w) ? ((km1 + p_w - 1) / p_w) : 0;
        Bit#(16) waste = (k_w > p_w) ? (f_w * p_w - km1) : 0;
        Bit#(P_BITS) first = (p_w >= k_w) ?
                             truncate(p_w - k_w + 1) : truncate(p_w - waste);
        mg.configure(rt_k, rt_p, ic, first);
    endmethod

    method Action start;
        ln.start;
        mg.start;
    endmethod

    method Action clean;
        ln.clean;
        mg.clean;
    endmethod

    method Bool drained = ln.drained && mg.drained;
endmodule
endpackage
