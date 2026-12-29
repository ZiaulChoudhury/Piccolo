package Core;
// mkCore: joins mkLine and mkMerge.

import FIFOF::*;
import SpecialFIFOs::*;
import Vector::*;
import linebuffer::*;
import merger::*;
#include "params.bsvh"

interface Core;
    method Action put(Bit#(IN_WIDTH) strip);
    method Bool   put_ready;
    method ActionValue#(Tuple2#(Vector#(P_MAX, Bit#(WIN_BITS)),
                                 Bit#(P_MAX))) get_beat;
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

    // Link rule: implicit conditions from get/put guard firing
    rule rl_link;
        let agg <- ln.get;
        mg.put(agg);
    endrule

    Reg#(Bit#(K_BITS))  cfg_k  <- mkReg(0);
    Reg#(Bit#(P_BITS))  cfg_p  <- mkReg(0);

    method Action put(Bit#(IN_WIDTH) strip);
        ln.put(strip);
    endmethod
    method Bool put_ready = ln.put_ready;

    method ActionValue#(Tuple2#(Vector#(P_MAX, Bit#(WIN_BITS)), Bit#(P_MAX))) get_beat;
        let v <- mg.get_beat;
        return v;
    endmethod
    method Bool get_ready = mg.get_ready;

    method Action configure(Bit#(K_BITS) rt_k, Bit#(P_BITS) rt_p, Bit#(IC_BITS) ic);
        cfg_k <= rt_k;
        cfg_p <= rt_p;
        ln.configure(ic, rt_k, rt_p);
        // Compare in Bit#(16) to avoid width mismatches
        Bit#(16) p_w = zeroExtend(rt_p);
        Bit#(16) k_w = zeroExtend(rt_k);
        // For P >= K: first band has P-K+1 valid lanes
        // For P < K: all P lanes are valid after fill
        Bit#(P_BITS) first = (p_w >= k_w) ?
                             truncate(p_w - k_w + 1) : rt_p;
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
