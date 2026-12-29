package merger;
// mkMerge: column extraction and window assembly.
//
// P_MAX window registers of K_MAX*K_MAX elements. Each accepted aggregate
// shifts every window by one column of K elements and inserts the new column.
// The output is presented directly from these registers: while a beat waits,
// put is not ready and the registers hold. There is no output queue.
//
// Layout of a lane for runtime K: element e holds column e/K counted from the
// right, row e%K counted from the top. Elements K*K and above are undefined.

import Vector     :: *;
import linebuffer :: *;
#include "params.bsvh"

typedef Vector#(WIN_ELEMS, Elem) Window;

interface Merge;
   method Action start (Bit#(K_BITS) k);
   method Action put (Aggregate a);
   (* always_ready *)
   method Bool out_valid;
   (* always_ready *)
   method Vector#(P_MAX, Window) out_windows;
   (* always_ready *)
   method Bit#(P_MAX) out_mask;
   method Action out_deq;
endinterface

(* synthesize *)
module mkMerge (Merge);
#if FIXED_MODE
   Bit#(K_BITS) k = fromInteger (K_MAX);
#else
   Reg#(Bit#(K_BITS)) k <- mkRegU;
#endif

   Vector#(P_MAX, Reg#(Window)) win   <- replicateM (mkRegU);
   Reg#(Bit#(P_BITS))           lanes <- mkRegU;
   // Ports: 0 out_deq, 1 put, 2 start.
   Array#(Reg#(Bool))           valid <- mkCReg (3, False);

   method Action start (Bit#(K_BITS) k_in);
#if FIXED_MODE
#else
      k <= k_in;
#endif
      valid[2] <= False;
   endmethod

   method Action put (Aggregate a) if (! valid[1]);
      for (Integer i = 0; i < P_MAX; i = i + 1) begin
         Window w = win[i];
         Window n = newVector;
         for (Integer e = 0; e < WIN_ELEMS; e = e + 1) begin
            n[e] = (e < K_MAX) ? a.rows[i + e] : w[e - K_MAX];
            // Smaller K: only the K*K elements that K defines need a choice.
            for (Integer kk = 3; kk < K_MAX; kk = kk + 2)
               if ((FIXED_MODE == 0) && (e < kk * kk))
                  if (k == fromInteger (kk))
                     n[e] = (e < kk) ? a.rows[i + e] : w[e - kk];
         end
         win[i] <= n;
      end
      lanes    <= a.lanes;
      valid[1] <= a.emit;
   endmethod

   method Bool out_valid = valid[0];

   method Vector#(P_MAX, Window) out_windows = readVReg (win);

   method Bit#(P_MAX) out_mask;
      Bit#(P_MAX) m = 0;
      for (Integer i = 0; i < P_MAX; i = i + 1)
         m[i] = pack (lanes > fromInteger (i));
      return m;
   endmethod

   method Action out_deq if (valid[0]);
      valid[0] <= False;
   endmethod
endmodule

endpackage
