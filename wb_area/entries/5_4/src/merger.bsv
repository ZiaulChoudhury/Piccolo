package merger;
// mkMerge, cleaned for area measurement. See wb_area/README.md.
//
// Each accepted vector is cut into P columns of K elements by wiring, and every
// column is shifted into its window register. A beat is presented from the
// window registers themselves: while it waits, put is not ready and the
// registers hold.
//
// Layout of a window: the lowest K bytes are the newest (rightmost) column, top
// row first, then the column to its left, and so on.

import Vector :: *;
#include "params.bsvh"

interface Merge;
   method Action put (Bit#(MEMOUT) datas);
   method ActionValue#(Vector#(REPL, Bit#(OutBits))) get_beat;
   // Fixed when the sources are generated. The arguments are kept for the CPU
   // wrapper and are not stored.
   method Action configure (UInt#(6) a, UInt#(4) i, Bit#(KERNL) m, Bit#(4) bx, Bit#(SHIFT) br,
                            UInt#(16) wx);
   method Action clear_state;
   method Bool   drained;      // no beat waiting
endinterface

(* synthesize *)
module mkMerge (Merge);
   Vector#(REPL, Reg#(Vector#(WIN, Bit#(B)))) coax <- replicateM (mkRegU);
   Reg#(Bit#(COLBITS)) cx <- mkReg (0);
   // A complete beat is in coax. Ports: 0 get_beat, 1 put, 2 clear.
   Array#(Reg#(Bool)) beat_valid <- mkCReg (3, False);

   method Action put (Bit#(MEMOUT) datas) if (! beat_valid[1]);
      Vector#(REPLPADD, Bit#(B)) v = unpack (datas);
      for (Integer i = 0; i < REPL; i = i + 1) begin
         Vector#(KERNL, Bit#(B)) column = takeAt (i, v);
         Vector#(WINREST, Bit#(B)) older = take (coax[i]);
         coax[i] <= append (column, older);
      end
      cx <= (cx == fromInteger (IMG - 1)) ? 0 : cx + 1;
      beat_valid[1] <= (cx >= fromInteger (KERNL - 1));
   endmethod

   method ActionValue#(Vector#(REPL, Bit#(OutBits))) get_beat if (beat_valid[0]);
      beat_valid[0] <= False;
      return map (pack, readVReg (coax));
   endmethod

   method Action configure (UInt#(6) a, UInt#(4) i, Bit#(KERNL) m, Bit#(4) bx, Bit#(SHIFT) br,
                            UInt#(16) wx);
      noAction;
   endmethod

   method Action clear_state;
      cx            <= 0;
      beat_valid[2] <= False;
   endmethod

   method Bool drained = ! beat_valid[0];
endmodule

endpackage
