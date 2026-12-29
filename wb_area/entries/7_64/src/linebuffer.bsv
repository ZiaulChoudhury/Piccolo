package linebuffer;
// mkLine, cleaned for area measurement. See wb_area/README.md.
//
// Overlap FIFO: one word of K-1 elements per image column, exactly IMG words.
// It holds one word per column at all times after the first sweep, so its read
// and write pointers are both the column counter cx. The word of the current
// column is read ahead, so a strip can be joined in the cycle it is taken.
//
// A word keeps its newest row in the top element, directly below the new
// strip, so {strip, word} is contiguous in rows in every sweep.
//
// Phases, counted in whole sweeps:
//   sweep <  STORE_SWEEPS   store only (P < K)
//   sweep <  STEADY_SWEEP   fewer than K-1 rows are held; emit FIRST_LANES windows
//   sweep == STEADY_SWEEP   K-1 rows are held; emit P windows

import Vector    :: *;
import BRAMCore  :: *;
import ConfigReg :: *;
#include "params.bsvh"

interface Line;
   method Action put (Bit#(MEMIN) datas);
   method ActionValue#(Bit#(MEMOUT)) get;
   method Action clean_line;
   // K, P and the width are fixed when the sources are generated. The
   // arguments are kept for the CPU wrapper and are not stored.
   method Action configure (UInt#(16) ix, UInt#(2) tx, Bit#(SHIFT) _s1, Bit#(SHIFT) _s2,
                            Bit#(SHIFT) _s3, Bit#(SHIFT) _s4);
   method Bool   put_ready;
   method Bool   get_ready;
   method Bool   has_input;
   method Bool   drained;      // nothing in flight (the overlap FIFO may hold rows)
endinterface

(* synthesize *)
module mkLine (Line);
   BRAM_DUAL_PORT#(Bit#(COLBITS), Vector#(OVL, Bit#(B))) mem <- mkBRAMCore2 (IMG, False);

   // One-entry input queue. Ports: 0 dequeue, 1 enqueue, 2 clear.
   Array#(Reg#(Bool))   inQ_valid <- mkCReg (3, False);
   Reg#(Bit#(MEMIN))    inQ_data  <- mkRegU;

   // rl_read_ahead must see the value from before this cycle's update.
   Reg#(Bit#(COLBITS))  cx        <- mkConfigReg (0);
   Reg#(Bit#(SWEEPBITS)) sweep    <- mkReg (0);
   PulseWire            pw_take   <- mkPulseWireOR;

   Bool last_col  = (cx == fromInteger (IMG - 1));
   Bit#(COLBITS) cx_next = last_col ? 0 : cx + 1;
   Bool can_emit  = (sweep >= fromInteger (STORE_SWEEPS));

   // joined[0] is the oldest element of the word, joined[OVL] the top row of the strip.
   Vector#(REPLPADD, Bit#(B)) joined = append (mem.b.read, unpack (inQ_data));

   (* fire_when_enabled, no_implicit_conditions *)
   rule rl_read_ahead;
      mem.b.put (False, pw_take ? cx_next : cx, ?);
   endrule

   // Dequeue the strip and write the newest K-1 rows of the column back.
   function Action fa_take;
      action
         Vector#(OVL, Bit#(B)) newest = takeAt (REPL, joined);
         mem.a.put (True, cx, newest);
         inQ_valid[0] <= False;
         pw_take.send;
         cx <= cx_next;
         if (last_col && sweep != fromInteger (STEADY_SWEEP))
            sweep <= sweep + 1;
      endaction
   endfunction

#if STORE_SWEEPS > 0
   (* fire_when_enabled *)
   rule rl_store_only (inQ_valid[0] && ! can_emit);
      fa_take;
   endrule
#endif

   method Action put (Bit#(MEMIN) datas) if (! inQ_valid[1]);
      inQ_valid[1] <= True;
      inQ_data     <= datas;
   endmethod

   method ActionValue#(Bit#(MEMOUT)) get if (inQ_valid[0] && can_emit);
      fa_take;
      Vector#(REPLPADD, Bit#(B)) v = joined;
#if FIRST_SHIFT > 0
      // Before K-1 rows are held, the oldest row sits FIRST_SHIFT elements up.
      if (sweep != fromInteger (STEADY_SWEEP))
         for (Integer i = 0; i + FIRST_SHIFT < REPLPADD; i = i + 1)
            v[i] = joined[i + FIRST_SHIFT];
#endif
      return pack (v);
   endmethod

   method Action configure (UInt#(16) ix, UInt#(2) tx, Bit#(SHIFT) _s1, Bit#(SHIFT) _s2,
                            Bit#(SHIFT) _s3, Bit#(SHIFT) _s4);
      noAction;
   endmethod

   method Action clean_line;
      inQ_valid[2] <= False;
      cx           <= 0;
      sweep        <= 0;
   endmethod

   method Bool put_ready = ! inQ_valid[1];
   method Bool get_ready = inQ_valid[0] && can_emit;
   method Bool has_input = inQ_valid[0];
   method Bool drained   = ! inQ_valid[0];
endmodule

endpackage
