package TbLineMerge;
// Standalone mkLine + mkMerge testbench, adapted from window_poc/TbLineMerge.bsv.
//
// Two frames run back to back with clean_line/clear_state between them, as the
// CPU wrapper does. The cycle of every beat is logged. The data of a beat is
// logged when all beats are checked (TB_CHECK_ALL), or when it is one of the
// first or last 4 of its sweep. tb/check.py does all checking.

import Vector     :: *;
// In the order the Piccolo build compiles them: bsc's choice of wire names
// depends on it.
import merger     :: *;
import linebuffer :: *;
#include "params.bsvh"
#include "tb_config.bsvh"

#define NCOL (IMG - KERNL + 1)

(* synthesize *)
module mkTbLineMerge ();
   Line  px <- mkLine;
   Merge mx <- mkMerge;

   Reg#(File)      fd    <- mkRegU;
   Reg#(UInt#(3))  st    <- mkReg (0);
   Reg#(UInt#(4))  frame <- mkReg (0);
   Reg#(UInt#(32)) cyc   <- mkReg (0);
   Reg#(UInt#(16)) row   <- mkReg (0);
   Reg#(UInt#(16)) col   <- mkReg (0);
   Reg#(UInt#(16)) ocol  <- mkReg (0);
   Reg#(UInt#(8))  quiet <- mkReg (0);
   Reg#(Bit#(32))  rnd   <- mkReg (32'h1234_5679);

   // Same asymmetric pattern as the original suite. The offset makes the
   // second frame different.
   function Bit#(8) fn_pix (UInt#(16) r0, UInt#(16) c0);
      Bit#(16) r = pack (r0 + 37 * extend (frame));
      Bit#(16) c = pack (c0);
      Bit#(16) a = (r << 4) + (r << 1) + r + (r >> 3);
      Bit#(16) b = (c << 3) + (c << 1) + c + (c >> 5);
      return truncate (a ^ (b + (r << 2)));
   endfunction

   Bool stall_in  = (TB_STALL != 0) && (rnd[1:0] == 0);
   Bool stall_out = (TB_STALL != 0) && (rnd[9:8] == 0 || rnd[14:12] < 3);

   rule rl_tick;
      cyc <= cyc + 1;
      rnd <= {rnd[30:0], rnd[31] ^ rnd[21] ^ rnd[1] ^ rnd[0]};
   endrule

   rule rl_open (st == 0);
      let x <- $fopen ("tb.log", "w");
      fd <= x;
      st <= 1;
   endrule

   rule rl_clean (st == 1);
      px.clean_line;
      mx.clear_state;
      row  <= 0;
      col  <= 0;
      ocol <= 0;
      st   <= 2;
   endrule

   // Called as the CPU wrapper does. The arguments are unused inputs of both
   // modules, so their values do not matter.
   rule rl_configure (st == 2);
      px.configure (IMG, 0, 0, 0, 0, KERNL - 1);
      mx.configure (KERNL, KERNL - 1, fromInteger ((2 ** KERNL) - 1), 0, 0, IMG);
      st <= 3;
   endrule

   (* fire_when_enabled *)
   rule rl_line_to_merge;
      let d <- px.get;
      mx.put (d);
   endrule

   rule rl_drive (st == 3 && row < TB_SWEEPS * REPL && ! stall_in);
      Vector#(REPL, Bit#(8)) s = newVector;
      for (Integer i = 0; i < REPL; i = i + 1)
         s[i] = fn_pix (row + fromInteger (i), col);
      px.put (pack (s));
      $fwrite (fd, "I %0d %0d\n", frame, cyc);
      if (col == IMG - 1) begin
         col <= 0;
         row <= row + REPL;
      end
      else
         col <= col + 1;
   endrule

   rule rl_sink (st == 3 && ! stall_out);
      let beat <- mx.get_beat;
      $fwrite (fd, "O %0d %0d", frame, cyc);
      // Lane by lane: Verilator prints at most 8192 bits per argument.
      if (TB_CHECK_ALL != 0 || ocol < 4 || ocol >= NCOL - 4)
         for (Integer i = 0; i < REPL; i = i + 1)
            $fwrite (fd, " %h", beat[i]);
      $fwrite (fd, "\n");
      ocol  <= (ocol == NCOL - 1) ? 0 : ocol + 1;
   endrule

   // Wait for the pipeline to empty, then long enough to catch extra beats.
   rule rl_finish (st == 3 && row == TB_SWEEPS * REPL && px.drained && mx.drained);
      quiet <= (quiet == 63) ? 0 : quiet + 1;
      if (quiet == 63) begin
         frame <= frame + 1;
         st    <= (frame + 1 == TB_FRAMES) ? 4 : 1;
      end
   endrule

   rule rl_done (st == 4);
      $fwrite (fd, "E\n");
      $fclose (fd);
      $finish (0);
   endrule

   rule rl_timeout (cyc == TB_FRAMES * TB_SWEEPS * IMG * 40 + 4000);
      $display ("TIMEOUT frame %0d row %0d col %0d", frame, row, col);
      $finish (1);
   endrule
endmodule

endpackage
