package merger;
// mkMerge with K and W set at runtime. Derived from wb_area/src/merger.bsv.
//
// One grid of 24 rows by 9 columns replaces the 16 separate window registers.
// Column 0 is the newest. An accepted column shifts the whole grid by one.
//
// Lane i of a beat is the 9 x 9 block whose top row is grid row i: element
// x * 9 + y is column x from the newest, row y from the top. mkLine aligns the
// rows, so this holds for every K, and a smaller K uses the part x < K, y < K of
// the same block. No element is selected by K here. K only decides when the
// first beat of a sweep is complete.

import Vector :: *;
#include "params.bsvh"

interface Merge;
   method Action put (Bit#(MEMOUT) datas);
   method ActionValue#(Vector#(REPL, Bit#(OutBits))) get_beat;
   // The current K and W-1, as for mkLine.
   (* always_ready, always_enabled *)
   method Action configure (Bit#(4) k, Bit#(COLBITS) w_minus_1);
   method Action clear_state;
   method Bool   drained;      // no beat waiting
endinterface

(* synthesize *)
module mkMerge (Merge);
   // grid[x][r]: column x from the newest, row r
   Vector#(KERNL, Reg#(Vector#(REPLPADD, Bit#(B)))) grid <- replicateM (mkRegU);
   Reg#(Bit#(COLBITS)) cx <- mkReg (0);
   // A complete beat is in the grid. Ports: 0 get_beat, 1 put, 2 clear.
   Array#(Reg#(Bool)) beat_valid <- mkCReg (3, False);

   Wire#(Bit#(4))       k_now  <- mkBypassWire;
   Wire#(Bit#(COLBITS)) w_last <- mkBypassWire;

   method Action put (Bit#(MEMOUT) datas) if (! beat_valid[1]);
      grid[0] <= unpack (datas);
      for (Integer x = 1; x < KERNL; x = x + 1)
         grid[x] <= grid[x - 1];
      cx <= (cx == w_last) ? 0 : cx + 1;
      beat_valid[1] <= (cx >= zeroExtend (k_now - 1));
   endmethod

   method ActionValue#(Vector#(REPL, Bit#(OutBits))) get_beat if (beat_valid[0]);
      beat_valid[0] <= False;
      Vector#(REPL, Bit#(OutBits)) beat = newVector;
      for (Integer i = 0; i < REPL; i = i + 1) begin
         Vector#(WIN, Bit#(B)) lane = newVector;
         for (Integer x = 0; x < KERNL; x = x + 1)
            for (Integer y = 0; y < KERNL; y = y + 1)
               lane[x * KERNL + y] = grid[x][i + y];
         beat[i] = pack (lane);
      end
      return beat;
   endmethod

   method Action configure (Bit#(4) k, Bit#(COLBITS) w_minus_1);
      k_now  <= k;
      w_last <= w_minus_1;
   endmethod

   method Action clear_state;
      cx            <= 0;
      beat_valid[2] <= False;
   endmethod

   method Bool drained = ! beat_valid[0];
endmodule

endpackage
