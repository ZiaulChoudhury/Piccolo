package linebuffer;
// Cleaned mkLine for K_MAX=9 P_MAX=2 IC_MAX=1024 D=8.
// No perf counters, no barrel shifters, no deep queues.

import FIFOF::*;
import SpecialFIFOs::*;
import Vector::*;
import BRAMCore::*;
#include "params.bsvh"

interface Line;
    method Action put(Bit#(IN_WIDTH) strip);
    method Bool   put_ready;
    method ActionValue#(Bit#(AGG_WIDTH)) get;
    method Bool   get_ready;
    method Action configure(Bit#(IC_BITS) ic, Bit#(K_BITS) rt_k, Bit#(P_BITS) rt_p);
    method Action start;
    method Action clean;
    method Bool   drained;
endinterface

(* synthesize *)
module mkLine(Line);
    // Overlap memory: true dual-port BRAM, 64 bits wide x 1024 deep
    BRAM_DUAL_PORT#(Bit#(IC_BITS), Bit#(OVL_WIDTH)) mem <-
        mkBRAMCore2(IC_MAX, False);

    // Minimal pipeline: depth-1 input, depth-2 output
    FIFOF#(Bit#(IN_WIDTH)) inQ <- mkPipelineFIFOF;
    FIFOF#(Bit#(AGG_WIDTH)) outQ <- mkFIFOF;

    // Configuration
    Reg#(Bit#(IC_BITS))   rg_ic      <- mkReg(0);
    Reg#(Bit#(K_BITS))    rg_k       <- mkReg(0);
    Reg#(Bit#(P_BITS))    rg_p       <- mkReg(0);
    Reg#(Bool)            rg_started <- mkReg(False);

    // Phase control
    Reg#(Bit#(FILL_BITS)) rg_fill_stored <- mkReg(0);
    Reg#(Bit#(FILL_BITS)) rg_fill_need   <- mkReg(0);
    Reg#(Bool)            rg_filling      <- mkReg(True);
    Reg#(Bool)            rg_first_sweep  <- mkReg(True);

    // Column counter
    Reg#(Bit#(IC_BITS))   rg_col <- mkReg(0);

    // Steady-state BRAM read pipeline
    Reg#(Bool)            rg_rd_pend   <- mkReg(False);
    Reg#(Bit#(IN_WIDTH))  rg_rd_strip  <- mkRegU;
    Reg#(Bit#(IC_BITS))   rg_rd_col    <- mkRegU;

    // Fill RMW pipeline
    Reg#(Bool)            rg_fill_rd_pend  <- mkReg(False);
    Reg#(Bit#(IN_WIDTH))  rg_fill_rd_strip <- mkRegU;
    Reg#(Bit#(IC_BITS))   rg_fill_rd_col   <- mkRegU;

    // Drained tracking (plain counter pair, not FIFO notEmpty)
    Reg#(Bit#(16))        fl_in  <- mkReg(0);
    Reg#(Bit#(16))        fl_out <- mkReg(0);

    Bit#(IC_BITS) last_col = rg_ic - 1;

    // ---- FILL PHASE (P < K): accumulate K-1 rows in memory ----

    // Fill sweep 0: write directly, shifted to correct overlap position
    // After sweep 0, overlap should have strip at positions [K-1-P..K-2]
    // This matches what the aggregate approach would produce from a zero BRAM read.
    rule rl_fill_first (rg_started && rg_filling && rg_fill_stored == 0 &&
                        !rg_fill_rd_pend && inQ.notEmpty);
        let strip = inQ.first; inQ.deq;
        // Shift strip to correct position in overlap: left by (K-1-P)*D bits
        // For K-1 >= P (which is always true in fill), offset = K-1-P >= 0
        Bit#(16) fill_off = (zeroExtend(rg_k) - 1 - zeroExtend(rg_p)) * fromInteger(D_BITS);
        Bit#(OVL_WIDTH) ovl = zeroExtend(strip) << fill_off;
        mem.a.put(True, rg_col, ovl);
        if (rg_col == last_col) begin
            rg_col <= 0;
            Bit#(FILL_BITS) new_stored = rg_fill_stored + zeroExtend(rg_p);
            rg_fill_stored <= new_stored;
            if (new_stored >= rg_fill_need)
                rg_filling <= False;
        end
        else
            rg_col <= rg_col + 1;
    endrule

    // Fill sweeps > 0: use same aggregate formation as steady state
    // but skip output. Read overlap, combine with strip, write back new last K-1.
    rule rl_fill_rmw_rd (rg_started && rg_filling && rg_fill_stored > 0 &&
                         !rg_fill_rd_pend && inQ.notEmpty);
        let strip = inQ.first; inQ.deq;
        mem.b.put(False, rg_col, ?);
        rg_fill_rd_pend  <= True;
        rg_fill_rd_strip <= strip;
        rg_fill_rd_col   <= rg_col;
    endrule

    // Fill RMW stage 2: form aggregate, write back last K-1 elements
    rule rl_fill_rmw_wr (rg_fill_rd_pend);
        let old_ovl = mem.b.read();
        // Form aggregate same as steady state: overlap | (strip << (K-1)*D)
        Bit#(AGG_WIDTH) agg = zeroExtend(old_ovl);
        Bit#(16) lsh = (zeroExtend(rg_k) - 1) * fromInteger(D_BITS);
        Bit#(AGG_WIDTH) strip_shifted = zeroExtend(rg_fill_rd_strip) << lsh;
        agg = agg | strip_shifted;
        // Write back the last K-1 elements (same as steady state overlap extraction)
        Bit#(16) rsh = zeroExtend(rg_p) * fromInteger(D_BITS);
        Bit#(AGG_WIDTH) agg_shifted = agg >> rsh;
        Bit#(OVL_WIDTH) new_ovl = truncate(agg_shifted);
        mem.a.put(True, rg_fill_rd_col, new_ovl);
        rg_fill_rd_pend <= False;
        if (rg_fill_rd_col == last_col) begin
            rg_col <= 0;
            Bit#(FILL_BITS) new_stored = rg_fill_stored + zeroExtend(rg_p);
            rg_fill_stored <= new_stored;
            if (new_stored >= rg_fill_need)
                rg_filling <= False;
        end
        else
            rg_col <= rg_fill_rd_col + 1;
    endrule

    // ---- FIRST SWEEP (P >= K): forward strip, store overlap ----
    rule rl_first_sweep (rg_started && !rg_filling && rg_first_sweep &&
                         inQ.notEmpty && outQ.notFull);
        let strip = inQ.first; inQ.deq;
        Bit#(AGG_WIDTH) agg = zeroExtend(strip);
        outQ.enq(agg);
        fl_out <= fl_out + 1;
        // Store overlap: last K-1 elements = shift right by (P-K+1)*D bits
        Bit#(16) osh = (zeroExtend(rg_p) - zeroExtend(rg_k) + 1) * fromInteger(D_BITS);
        Bit#(IN_WIDTH) sr = strip >> osh;
        Bit#(OVL_WIDTH) ovl = zeroExtend(sr);
        mem.a.put(True, rg_col, ovl);
        if (rg_col == last_col) begin
            rg_col <= 0;
            rg_first_sweep <= False;
        end
        else
            rg_col <= rg_col + 1;
    endrule

    // ---- STEADY STATE: read overlap, form aggregate, write back ----
    // Stage 1: issue BRAM read
    rule rl_ss_read (rg_started && !rg_filling && !rg_first_sweep &&
                     !rg_rd_pend && inQ.notEmpty);
        let strip = inQ.first; inQ.deq;
        mem.b.put(False, rg_col, ?);
        rg_rd_strip <= strip;
        rg_rd_col   <= rg_col;
        rg_rd_pend  <= True;
        if (rg_col == last_col)
            rg_col <= 0;
        else
            rg_col <= rg_col + 1;
    endrule

    // Stage 2: form aggregate, enqueue, write new overlap
    rule rl_ss_combine (rg_rd_pend && outQ.notFull);
        let old_ovl = mem.b.read();
        rg_rd_pend <= False;
        // Aggregate: overlap in low bits, strip shifted left by (K-1)*D bits
        Bit#(AGG_WIDTH) agg = zeroExtend(old_ovl);
        Bit#(16) lsh = (zeroExtend(rg_k) - 1) * fromInteger(D_BITS);
        Bit#(AGG_WIDTH) strip_shifted = zeroExtend(rg_rd_strip) << lsh;
        agg = agg | strip_shifted;
        outQ.enq(agg);
        fl_out <= fl_out + 1;
        // Write new overlap: last K-1 elements, at positions [P*D..]
        Bit#(16) rsh = zeroExtend(rg_p) * fromInteger(D_BITS);
        Bit#(AGG_WIDTH) agg_shifted = agg >> rsh;
        Bit#(OVL_WIDTH) new_ovl = truncate(agg_shifted);
        mem.a.put(True, rg_rd_col, new_ovl);
    endrule

    method Action put(Bit#(IN_WIDTH) strip) if (inQ.notFull);
        inQ.enq(strip);
        fl_in <= fl_in + 1;
    endmethod

    method Bool put_ready = inQ.notFull;

    method ActionValue#(Bit#(AGG_WIDTH)) get;
        outQ.deq;
        return outQ.first;
    endmethod

    method Bool get_ready = outQ.notEmpty;

    method Action configure(Bit#(IC_BITS) ic, Bit#(K_BITS) rt_k, Bit#(P_BITS) rt_p);
        rg_ic <= ic;
        rg_k  <= rt_k;
        rg_p  <= rt_p;
        rg_fill_need <= zeroExtend(rt_k - 1);
    endmethod

    method Action start;
        rg_started     <= True;
        rg_col         <= 0;
        rg_fill_stored <= 0;
        // Compare P and K in a wide enough type
        Bit#(16) p16 = zeroExtend(rg_p);
        Bit#(16) k16 = zeroExtend(rg_k);
        rg_first_sweep <= (p16 >= k16);
        rg_filling     <= (p16 < k16);
        rg_rd_pend     <= False;
        rg_fill_rd_pend <= False;
    endmethod

    method Action clean;
        rg_started     <= False;
        rg_col         <= 0;
        rg_fill_stored <= 0;
        rg_first_sweep <= True;
        rg_filling     <= True;
        rg_rd_pend     <= False;
        rg_fill_rd_pend <= False;
        fl_in <= 0;
        fl_out <= 0;
        inQ.clear;
        outQ.clear;
    endmethod

    method Bool drained = (fl_in == fl_out) && !rg_rd_pend && !rg_fill_rd_pend;
endmodule
endpackage
