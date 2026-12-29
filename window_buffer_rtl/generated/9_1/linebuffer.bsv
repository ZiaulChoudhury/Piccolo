package linebuffer;
// mkLine for K_MAX=9 P_MAX=1 IC_MAX=1024 D=8.  Configurable mode.

import FIFOF::*;
import SpecialFIFOs::*;
import BRAMCore::*;
#include "params.bsvh"

interface Line;
    method Action put(Bit#(IN_WIDTH) strip, Bit#(P_BITS) nvalid);
    method Bool   put_ready;
    method ActionValue#(Tuple2#(Bit#(AGG_WIDTH), Bit#(P_BITS))) get;
    method Bool   get_ready;
    method Action configure(Bit#(IC_BITS) ic, Bit#(K_BITS) rt_k, Bit#(P_BITS) rt_p);
    method Action start;
    method Action clean;
    method Bool   drained;
endinterface

(* synthesize *)
module mkLine(Line);
    BRAM_DUAL_PORT#(Bit#(IC_BITS), Bit#(OVL_WIDTH)) mem <-
        mkBRAMCore2(IC_MAX, False);  // non-pipelined: read data available next cycle

    // Input skid buffer (depth 1)
    Reg#(Bool)           rg_in_valid  <- mkReg(False);
    Reg#(Bit#(IN_WIDTH)) rg_in_strip  <- mkRegU;
    Reg#(Bit#(P_BITS))   rg_in_nvalid <- mkRegU;

    // Output pipeline FIFO (depth-1 for II=1)
    // Output FIFO (depth-2 for pipeline decoupling)
    FIFOF#(Tuple2#(Bit#(AGG_WIDTH), Bit#(P_BITS))) outQ <- mkFIFOF;

    // Configuration
    Reg#(Bit#(IC_BITS))   rg_ic      <- mkReg(0);
    Reg#(Bit#(K_BITS))    rg_k       <- mkReg(0);
    Reg#(Bit#(P_BITS))    rg_p       <- mkReg(0);
    Reg#(Bool)            rg_started <- mkReg(False);

    // Phase
    Reg#(Bit#(FILL_BITS)) rg_fill_stored <- mkReg(0);  // rows stored so far
    Reg#(Bit#(FILL_BITS)) rg_fill_need   <- mkReg(0);  // K-1
    Reg#(Bool)            rg_filling      <- mkReg(True);
    Reg#(Bool)            rg_first_sweep  <- mkReg(True);

    Reg#(Bit#(IC_BITS))   rg_col <- mkReg(0);

    // BRAM read latency register
    Reg#(Bool)            rg_rd_pend   <- mkReg(False);
    Reg#(Bit#(IN_WIDTH))  rg_rd_strip  <- mkRegU;
    Reg#(Bit#(IC_BITS))   rg_rd_col    <- mkRegU;
    Reg#(Bit#(P_BITS))    rg_rd_nvalid <- mkRegU;
    Reg#(Bool)            rg_rd_emit   <- mkRegU;

    // Drained: simple occupancy tracking
    Reg#(Bool)            rg_has_in    <- mkReg(False);  // input register occupied

    Bit#(IC_BITS) last_col = rg_ic - 1;
    Bit#(16) km1_bits = (zeroExtend(rg_k) - 1) * fromInteger(D_BITS);
    Bit#(16) p_bits_sh = zeroExtend(rg_p) * fromInteger(D_BITS);

    // ---- READ STAGE: issue BRAM read (fill sweeps > 0 or steady state) ----
    // Fires when: started, not in first fill sweep, have input, no pending read,
    //              and either output is free (for emit) or we're in fill (no emit needed)
    Bool can_read = rg_started && !rg_rd_pend && rg_has_in &&
                    !(rg_filling && rg_fill_stored == 0) &&  // not first fill sweep
                    !rg_first_sweep;  // not first sweep (P>=K uses rl_first_sweep)
    Bool will_emit = !rg_filling;  // non-fill reads produce output

    rule rl_read (can_read);
        let strip = rg_in_strip;
        let nv    = rg_in_nvalid;
        rg_has_in <= False;
        mem.b.put(False, rg_col, ?);
        rg_rd_strip  <= strip;
        rg_rd_col    <= rg_col;
        rg_rd_nvalid <= nv;
        rg_rd_emit   <= will_emit;
        rg_rd_pend   <= True;
        if (rg_col == last_col)
            rg_col <= 0;
        else
            rg_col <= rg_col + 1;
    endrule

    // ---- COMBINE STAGE ----
    // Handles both steady state and fill RMW.
    // For fill: forms aggregate in AGG_WIDTH to capture all F*P rows,
    //           emits if this is the final fill sweep, writes back last K-1.
    rule rl_combine (rg_rd_pend);
        let old_ovl = mem.b.read();
        rg_rd_pend <= False;
        let rd_strip = rg_rd_strip;
        let rd_col = rg_rd_col;
        let rd_nvalid = rg_rd_nvalid;
        let rd_emit = rg_rd_emit;

        // Always form the aggregate in AGG_WIDTH
        // For steady state: overlap + strip shifted by (K-1)*D
        // For fill: old_overlap + strip shifted by fill_stored*D
        Bit#(16) shift_amt = rd_emit ? km1_bits :
                             (zeroExtend(rg_fill_stored) * fromInteger(D_BITS));
        Bit#(AGG_WIDTH) agg = zeroExtend(old_ovl);
        Bit#(AGG_WIDTH) strip_shifted = zeroExtend(rd_strip) << shift_amt;
        agg = agg | strip_shifted;

        // Check if this fill sweep completes K-1 rows WITH waste
        // fill_completing is True only when F*P > K-1 (there is waste),
        // in which case the last fill sweep also emits partial windows.
        Bit#(16) total_after = zeroExtend(rg_fill_stored) + zeroExtend(rg_p);
        Bool has_waste = total_after > zeroExtend(rg_fill_need);
        Bool fill_completing = rg_filling && has_waste &&
            (total_after >= zeroExtend(rg_fill_need));
        Bool should_emit = rd_emit || fill_completing;

        if (should_emit)
            outQ.enq(tuple2(agg, rd_nvalid));

        // Write back overlap
        if (rd_emit || fill_completing) begin
            // Extract last K-1 from aggregate.
            // Steady state: total = K-1+P elements, remove bottom P.
            // Fill transition: total = fill_stored+P elements, remove bottom (fill_stored+P-(K-1)).
            Bit#(16) ovl_shift = rd_emit ? p_bits_sh :
                ((zeroExtend(rg_fill_stored) + zeroExtend(rg_p) - zeroExtend(rg_fill_need)) * fromInteger(D_BITS));
            Bit#(AGG_WIDTH) agg_sh = agg >> ovl_shift;
            Bit#(OVL_WIDTH) new_ovl = truncate(agg_sh);
            mem.a.put(True, rd_col, new_ovl);
        end
        else begin
            // Fill RMW (not yet complete): write back as OVL_WIDTH OR
            Bit#(OVL_WIDTH) new_ovl = truncate(agg);
            mem.a.put(True, rd_col, new_ovl);
        end

        // Update fill state at end of sweep
        if (rg_filling && rd_col == last_col) begin
            Bit#(FILL_BITS) ns = rg_fill_stored + zeroExtend(rg_p);
            rg_fill_stored <= ns;
            if (ns >= rg_fill_need)
                rg_filling <= False;
        end
    endrule

    // ---- FIRST FILL SWEEP: write strip to overlap at correct offset ----
    // Positions strip at [0..P-1] so overlap accumulates rows from row 0.
    rule rl_fill_first (rg_started && rg_filling && rg_fill_stored == 0 &&
                        !rg_rd_pend && rg_has_in);
        let strip = rg_in_strip;
        rg_has_in <= False;
        Bit#(OVL_WIDTH) ovl = zeroExtend(strip);
        mem.a.put(True, rg_col, ovl);
        if (rg_col == last_col) begin
            rg_col <= 0;
            Bit#(FILL_BITS) ns = rg_fill_stored + zeroExtend(rg_p);
            rg_fill_stored <= ns;
            if (ns >= rg_fill_need)
                rg_filling <= False;
        end
        else
            rg_col <= rg_col + 1;
    endrule

    // ---- FIRST SWEEP (P >= K): forward strip, store overlap ----
    rule rl_first_sweep (rg_started && !rg_filling && rg_first_sweep &&
                         rg_has_in && outQ.notFull && !rg_rd_pend);
        let strip = rg_in_strip;
        let nv    = rg_in_nvalid;
        rg_has_in <= False;
        Bit#(AGG_WIDTH) agg = zeroExtend(strip);
        outQ.enq(tuple2(agg, nv));
        // Store overlap: last K-1 elements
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

    method Action put(Bit#(IN_WIDTH) strip, Bit#(P_BITS) nvalid) if (!rg_has_in);
        rg_in_strip  <= strip;
        rg_in_nvalid <= nvalid;
        rg_has_in    <= True;
    endmethod
    method Bool put_ready = !rg_has_in;

    method ActionValue#(Tuple2#(Bit#(AGG_WIDTH), Bit#(P_BITS))) get if (outQ.notEmpty);
        let v = outQ.first; outQ.deq;
        return v;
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
        Bit#(16) p16 = zeroExtend(rg_p);
        Bit#(16) k16 = zeroExtend(rg_k);
        rg_first_sweep <= (p16 >= k16);
        rg_filling     <= (p16 < k16);
        rg_has_in      <= False;
        rg_rd_pend     <= False;
        outQ.clear;
    endmethod

    method Action clean;
        rg_started     <= False;
        rg_col         <= 0;
        rg_fill_stored <= 0;
        rg_first_sweep <= True;
        rg_filling     <= True;
        rg_has_in      <= False;
        rg_rd_pend     <= False;
        outQ.clear;
    endmethod

    method Bool drained = !rg_has_in && !rg_rd_pend && !outQ.notEmpty;
endmodule
endpackage
