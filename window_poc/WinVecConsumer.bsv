// Simulation model of a P-wide window consumer (vector drain mode).
// Not part of the window buffer: copies the former fn_win_sum combinational
// sum here, records every pixel of every window, and writes ordered dumps.

package WinVecConsumer;

export WinVecConsumer_IFC (..), mkWinVecConsumer, fn_win_sum;

import Vector :: *;

#include "params.bsvh"

function Bit #(32) fn_win_sum (Bit #(OutBits) w);
   Bit #(32) s = 0;
   for (Integer i = 0; i < WIN; i = i + 1) begin
      Bit #(8) pix = truncate (w >> fromInteger (i * 8));
      s = s + zeroExtend (pix);
   end
   return s;
endfunction

interface WinVecConsumer_IFC;
   method Bool accept;
   method Action put_beat (Vector #(REPL, Bit #(OutBits)) beat, Bit #(6) nvalid);
   method Bit #(32) win_taken;
endinterface

module mkWinVecConsumer (WinVecConsumer_IFC);

   Reg #(Bool)     rg_inited <- mkReg (False);
   Reg #(Bit #(2)) rg_mode   <- mkReg (0);   // 0=always, 1=slow, 2=random
   Reg #(Bit #(4)) rg_wait   <- mkReg (0);
   Reg #(Bit #(16)) rg_lfsr  <- mkReg (44129);
   Reg #(Bit #(32)) rg_taken <- mkReg (0);
   Reg #(File)     rg_fw     <- mkReg (InvalidFile);
   Reg #(File)     rg_fs     <- mkReg (InvalidFile);
   PulseWire       pw_took   <- mkPulseWire;

   function Bool fn_can_take;
      if (rg_mode == 0) return True;
      else if (rg_mode == 1) return (rg_wait == 0);
      else return (rg_lfsr[0] == 1);
   endfunction

   rule rl_init (! rg_inited);
      File fw <- $fopen ("vec_windows.bin", "wb");
      File fs <- $fopen ("vec_sums.bin", "wb");
      rg_fw <= fw;
      rg_fs <= fs;
      Bit #(2) m = 0;
      Bool slow <- $test$plusargs ("vec_stall_slow");
      Bool rnd  <- $test$plusargs ("vec_stall_random");
      if (slow) m = 1;
      else if (rnd) m = 2;
      rg_mode <= m;
      rg_inited <= True;
      $display ("WinVecConsumer: init mode=%0d (0=always 1=slow 2=random)", m);
   endrule

   rule rl_tick (rg_inited);
      if (pw_took && (rg_mode == 1))
	 rg_wait <= 8;
      else if (rg_wait != 0)
	 rg_wait <= rg_wait - 1;
      Bit #(16) l = rg_lfsr;
      rg_lfsr <= { l[14:0], l[15] ^ l[13] ^ l[12] ^ l[10] };
   endrule

   method Bool accept = rg_inited && fn_can_take;

   method Action put_beat (Vector #(REPL, Bit #(OutBits)) beat, Bit #(6) nvalid);
      Bit #(32) n = 0;
      for (Integer i = 0; i < REPL; i = i + 1) begin
	 if (fromInteger (i) < nvalid) begin
	    let w = beat[i];
	    for (Integer p = 0; p < WIN; p = p + 1) begin
	       Bit #(8) pix = truncate (w >> fromInteger (p * 8));
	       $fwrite (rg_fw, "%c", pix);
	    end
	    let s = fn_win_sum (w);
	    $fwrite (rg_fs, "%c", s[7:0]);
	    $fwrite (rg_fs, "%c", s[15:8]);
	    $fwrite (rg_fs, "%c", s[23:16]);
	    $fwrite (rg_fs, "%c", s[31:24]);
	    n = n + 1;
	 end
      end
      rg_taken <= rg_taken + n;
      pw_took.send;
   endmethod

   method Bit #(32) win_taken = rg_taken;
endmodule

endpackage
