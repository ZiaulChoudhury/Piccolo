package linebuffer;
// mkLine with K and W set at runtime. Derived from wb_area/src/linebuffer.bsv.
//
// The overlap memory has one word per column and is sized for K = 9: 8 elements.
// The bottom 8 rows of every strip are written back whatever K is, so a word does
// not depend on K. For K < 9 its older rows are not used.
//
// get returns the column that enters the window grid, already aligned: element 0
// is the top row of lane 0 for every K. That takes one multiplexer on the joined
// column, and it is the only place where K touches the data in this module.

import Vector    :: *;
import BRAMCore  :: *;
import ConfigReg :: *;
#include "params.bsvh"

interface Line;
   method Action put (Bit#(MEMIN) datas);
   method ActionValue#(Bit#(MEMOUT)) get;
   method Action clean_line;
   // The current K and W-1. The registers are in the CPU wrapper, which drives
   // these ports in every cycle. They may change only while the buffer is empty,
   // together with clean_line.
   (* always_ready, always_enabled *)
   method Action configure (Bit#(4) k, Bit#(COLBITS) w_minus_1);
   method Bool   put_ready;
   method Bool   get_ready;
   method Bool   has_input;
   method Bool   drained;      // nothing in flight (the overlap memory may hold rows)
endinterface

(* synthesize *)
module mkLine (Line);
   BRAM_DUAL_PORT#(Bit#(COLBITS), Vector#(OVL, Bit#(B))) mem <- mkBRAMCore2 (IMG, False);

   // One-entry input queue. Ports: 0 dequeue, 1 enqueue, 2 clear.
   Array#(Reg#(Bool))   inQ_valid <- mkCReg (3, False);
   Reg#(Bit#(MEMIN))    inQ_data  <- mkRegU;

   // Column, and read and write pointer of the overlap memory.
   // rl_read_ahead must see the value from before this cycle's update.
   Reg#(Bit#(COLBITS))  cx        <- mkConfigReg (0);
   Reg#(Bool)           first     <- mkReg (True);     // first sweep of the frame
   PulseWire            pw_take   <- mkPulseWire;

   Wire#(Bit#(4))       k_now     <- mkBypassWire;
   Wire#(Bit#(COLBITS)) w_last    <- mkBypassWire;

   Bool last_col = (cx == w_last);
   Bit#(COLBITS) cx_next = last_col ? 0 : cx + 1;

   (* fire_when_enabled, no_implicit_conditions *)
   rule rl_read_ahead;
      mem.b.put (False, pw_take ? cx_next : cx, ?);
   endrule

   method Action put (Bit#(MEMIN) datas) if (! inQ_valid[1]);
      inQ_valid[1] <= True;
      inQ_data     <= datas;
   endmethod

   method ActionValue#(Bit#(MEMOUT)) get if (inQ_valid[0]);
      Vector#(REPL, Bit#(B)) strip = unpack (inQ_data);
      // joined[0] is the oldest stored row, joined[OVL] the top row of the strip.
      Vector#(REPLPADD, Bit#(B)) joined = append (mem.b.read, strip);

      Vector#(OVL, Bit#(B)) newest = takeAt (REPL - OVL, strip);
      mem.a.put (True, cx, newest);
      inQ_valid[0] <= False;
      pw_take.send;
      cx <= cx_next;
      if (last_col) first <= False;

      // Shift by 8 in the first sweep, which has no stored rows, and by 9 - K
      // later: 6, 4, 2, 0 for K = 3, 5, 7, 9. sel is half of the shift.
      Bit#(4) unused = 9 - k_now;
      Bit#(3) sel = first ? 4 : unused[3:1];
      function Bit#(B) row (Integer j);
         return (j < REPLPADD) ? joined[j] : ?;
      endfunction
      Vector#(REPLPADD, Bit#(B)) v = newVector;
      for (Integer j = 0; j < REPLPADD; j = j + 1)
         case (sel)
            0:       v[j] = row (j);
            1:       v[j] = row (j + 2);
            2:       v[j] = row (j + 4);
            3:       v[j] = row (j + 6);
            default: v[j] = row (j + 8);
         endcase
      return pack (v);
   endmethod

   method Action clean_line;
      inQ_valid[2] <= False;
      cx           <= 0;
      first        <= True;
   endmethod

   method Action configure (Bit#(4) k, Bit#(COLBITS) w_minus_1);
      k_now  <= k;
      w_last <= w_minus_1;
   endmethod

   method Bool put_ready = ! inQ_valid[1];
   method Bool get_ready = inQ_valid[0];
   method Bool has_input = inQ_valid[0];
   method Bool drained   = ! inQ_valid[0];
endmodule

endpackage
