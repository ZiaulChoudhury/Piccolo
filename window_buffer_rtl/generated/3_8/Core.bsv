package Core;
// mkCore: mkLine feeding mkMerge, with valid/ready streams on both sides.

import Vector     :: *;
import linebuffer :: *;
import merger     :: *;
#include "params.bsvh"

interface Core;
   // Load K, P and I_c, clear all control state, begin a frame. Anything in
   // flight is dropped, so wait for idle to keep the previous frame intact.
   method Action start (Bit#(K_BITS) k, Bit#(P_BITS) p, Bit#(IC_BITS) ic);

   // Input stream. Element i of the strip is row row0+i of the current column.
   // nrows (1 .. P) is the number of rows of this strip inside the image.
   method Action put (Vector#(P_MAX, Elem) strip, Bit#(P_BITS) nrows);
   (* always_ready *)
   method Bool in_ready;

   // Output stream. Windows and mask are stable while out_valid is high.
   (* always_ready *)
   method Bool out_valid;
   (* always_ready *)
   method Vector#(P_MAX, Window) out_windows;
   (* always_ready *)
   method Bit#(P_MAX) out_mask;
   method Action out_deq;

   // Nothing in flight and no beat waiting.
   (* always_ready *)
   method Bool idle;
endinterface

(* synthesize *)
module mkCore (Core);
   Line  ln <- mkLine;
   Merge mg <- mkMerge;

   (* fire_when_enabled *)
   rule rl_link;
      let a <- ln.get;
      mg.put (a);
   endrule

   method Action start (Bit#(K_BITS) k, Bit#(P_BITS) p, Bit#(IC_BITS) ic);
      ln.start (k, p, ic);
      mg.start (k);
   endmethod

   method Action put (Vector#(P_MAX, Elem) strip, Bit#(P_BITS) nrows) = ln.put (strip, nrows);
   method Bool in_ready = ln.in_ready;

   method Bool out_valid = mg.out_valid;
   method Vector#(P_MAX, Window) out_windows = mg.out_windows;
   method Bit#(P_MAX) out_mask = mg.out_mask;
   method Action out_deq = mg.out_deq;

   method Bool idle = ln.idle && ! mg.out_valid;
endmodule

endpackage
