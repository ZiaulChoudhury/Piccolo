package linebuffer;
// mkLine: overlap memory and aggregate formation.
//
// One pipeline stage. put issues the memory read for the current column and
// registers the strip next to it. get sees the memory output, forms the
// aggregate combinationally, and writes the updated overlap back.
//
// The overlap word keeps the newest row in its top element, directly below
// the incoming strip, so {strip, overlap} is always contiguous in rows. The
// first sweep, the fill sweeps and steady state all use this one datapath.

import Vector   :: *;
import BRAMCore :: *;
#include "params.bsvh"

typedef Bit#(D_BITS) Elem;

typedef struct {
   Vector#(AGG_ELEMS, Elem) rows;    // rows[0] is the top row of lane 0
   Bit#(P_BITS)             lanes;   // lanes 0 .. lanes-1 hold complete windows
   Bool                     emit;    // this column completes a beat
} Aggregate deriving (Bits);

// True if bit i of the generation-time mask is set.
function Bool fn_in_mask (Integer mask, Integer i) = (mod (div (mask, 2 ** i), 2) == 1);

interface Line;
   // Load the configuration, drop anything in flight, begin a frame.
   method Action start (Bit#(K_BITS) k, Bit#(P_BITS) p, Bit#(IC_BITS) ic);
   // One strip. nrows is the number of rows of the strip inside the image.
   method Action put (Vector#(P_MAX, Elem) strip, Bit#(P_BITS) nrows);
   (* always_ready *)
   method Bool in_ready;
   method ActionValue#(Aggregate) get;
   (* always_ready *)
   method Bool idle;
endinterface

(* synthesize *)
module mkLine (Line);
   BRAM_DUAL_PORT#(Bit#(COL_BITS), Vector#(OVL_ELEMS, Elem)) mem
      <- mkBRAMCore2 (IC_MAX, False);

#if FIXED_MODE
   Bit#(S_BITS)   km1      = fromInteger (K_MAX - 1);
   Bit#(P_BITS)   p        = fromInteger (P_MAX);
   Bit#(COL_BITS) last_col = fromInteger (IC_MAX - 1);
#else
   Reg#(Bit#(S_BITS))   km1      <- mkRegU;
   Reg#(Bit#(P_BITS))   p        <- mkRegU;    // a power of two, so one-hot
   Reg#(Bit#(COL_BITS)) last_col <- mkRegU;
#endif

   Reg#(Bool)           running <- mkReg (False);
   Reg#(Bit#(COL_BITS)) col     <- mkRegU;
   Reg#(Bit#(S_BITS))   stored  <- mkRegU;     // rows held per column, at most K-1

   // Stage 1, aligned with the memory output. Ports: 0 get, 1 put, 2 start.
   Array#(Reg#(Bool))            s1_valid  <- mkCReg (3, False);
   Reg#(Vector#(P_MAX, Elem))    s1_strip  <- mkRegU;
   Reg#(Bit#(COL_BITS))          s1_col    <- mkRegU;
   Reg#(Bit#(S_BITS))            s1_stored <- mkRegU;
   Reg#(Bit#(P_BITS))            s1_lanes  <- mkRegU;
   Reg#(Bool)                    s1_emit   <- mkRegU;

   method Action start (Bit#(K_BITS) k, Bit#(P_BITS) p_in, Bit#(IC_BITS) ic);
#if FIXED_MODE
#else
      km1      <= truncate (k - 1);
      p        <= p_in;
      last_col <= truncate (ic - 1);
#endif
      running     <= True;
      col         <= 0;
      stored      <= 0;
      s1_valid[2] <= False;
   endmethod

   method Action put (Vector#(P_MAX, Elem) strip, Bit#(P_BITS) nrows)
         if (running && ! s1_valid[1]);
      // Rows available in the aggregate are stored + nrows. Lane j needs
      // rows j .. j+K-1, so the complete lanes are 0 .. stored+nrows-K.
      Int#(CALC_BITS) n = unpack (zeroExtend (stored)) + unpack (zeroExtend (nrows))
                          - unpack (zeroExtend (km1));
      Bit#(CALC_BITS) sum = zeroExtend (stored) + zeroExtend (p);

      mem.b.put (False, col, ?);
      s1_valid[1] <= True;
      s1_strip    <= strip;
      s1_col      <= col;
      s1_stored   <= stored;
      s1_lanes    <= (n > 0) ? truncate (pack (n)) : 0;
      s1_emit     <= (n > 0) && (col >= zeroExtend (km1));

      if (col == last_col) begin
         col    <= 0;
         stored <= (sum >= zeroExtend (km1)) ? km1 : truncate (sum);
      end
      else
         col <= col + 1;
   endmethod

   method Bool in_ready = running && ! s1_valid[1];

   method ActionValue#(Aggregate) get if (s1_valid[0]);
      Vector#(AGG_ELEMS, Elem) agg = append (mem.b.read, s1_strip);
      s1_valid[0] <= False;

      // Updated overlap: drop the P oldest elements.
      Vector#(OVL_ELEMS, Elem) ovl = newVector;
      for (Integer m = 0; m < OVL_ELEMS; m = m + 1) begin
         ovl[m] = agg[m + P_MAX];
         for (Integer i = 0; 2 ** i < P_MAX; i = i + 1)
            if (p[i] == 1)
               ovl[m] = agg[m + 2 ** i];
      end
      mem.a.put (True, s1_col, ovl);

      // Bring the oldest stored row to element 0. ALIGN_MASK lists the values
      // of stored that can occur in a sweep that emits.
      Vector#(AGG_ELEMS, Elem) rows = agg;
      for (Integer e = 0; e < AGG_ELEMS; e = e + 1)
         for (Integer s = 0; s < K_MAX - 1; s = s + 1)
            if (fn_in_mask (ALIGN_MASK, s) && (K_MAX - 1 - s + e < AGG_ELEMS))
               if (s1_stored == fromInteger (s))
                  rows[e] = agg[K_MAX - 1 - s + e];

      return Aggregate { rows: rows, lanes: s1_lanes, emit: s1_emit };
   endmethod

   method Bool idle = ! s1_valid[0];
endmodule

endpackage
