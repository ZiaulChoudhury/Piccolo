package TbCore;
// Runs a list of frames on one mkCore instance and logs what happens. All
// checking is done by tb/check.py from the log.
//
// tb_frames.bsvh (written by tb/run_tests.py) defines TB_FRAMES and
// fn_frame(f), which returns the settings of frame f.

import Vector     :: *;
import linebuffer :: *;
import merger     :: *;
import Core       :: *;
#include "params.bsvh"

typedef struct {
   UInt#(16) k;
   UInt#(16) p;
   UInt#(16) w;
   UInt#(16) h;
   Bool      stall_in;
   Bool      stall_out;
} Frame deriving (Bits);

#include "tb_frames.bsvh"

typedef enum { Start, Run, Done } State deriving (Bits, Eq);

(* synthesize *)
module mkTbCore ();
   Core core <- mkCore;

   Reg#(File)      fd    <- mkRegU;
   Reg#(Bool)      open  <- mkReg (False);
   Reg#(State)     st    <- mkReg (Start);
   Reg#(UInt#(16)) f     <- mkReg (0);
   Reg#(UInt#(32)) cyc   <- mkReg (0);
   Reg#(UInt#(32)) quiet <- mkReg (0);
   Reg#(UInt#(16)) row   <- mkRegU;
   Reg#(UInt#(16)) col   <- mkRegU;
   Reg#(Bit#(32))  rnd   <- mkReg (32'h1234_5679);

   // Output stability while the sink stalls
   Reg#(Bool)                    held   <- mkReg (False);
   Reg#(Vector#(P_MAX, Window))  held_w <- mkRegU;
   Reg#(Bit#(P_MAX))             held_m <- mkRegU;

   Frame fr = fn_frame (f);

   // Same pattern as window_poc/tb_line_merge_suite.py; the row offset makes
   // consecutive frames differ.
   function Bit#(8) fn_pix (UInt#(16) r0, UInt#(16) c0);
      Bit#(16) r = pack (r0 + 37 * f);
      Bit#(16) c = pack (c0);
      Bit#(16) a = (r << 4) + (r << 1) + r + (r >> 3);
      Bit#(16) b = (c << 3) + (c << 1) + c + (c >> 5);
      return truncate (a ^ (b + (r << 2)));
   endfunction

   Bool stall_in  = fr.stall_in  && (rnd[1:0] != 0);
   Bool stall_out = fr.stall_out && (rnd[9:8] == 0 || rnd[14:12] < 3);

   rule rl_tick;
      cyc <= cyc + 1;
      rnd <= {rnd[30:0], rnd[31] ^ rnd[21] ^ rnd[1] ^ rnd[0]};
   endrule

   rule rl_open (! open);
      let x <- $fopen ("tb.log", "w");
      fd   <= x;
      open <= True;
   endrule

   rule rl_start (open && st == Start);
      core.start (truncate (pack (fr.k)), truncate (pack (fr.p)), truncate (pack (fr.w)));
      row <= 0;
      col <= 0;
      st  <= Run;
   endrule

   rule rl_drive (st == Run && row < fr.h && ! stall_in);
      Vector#(P_MAX, Elem) s = replicate ('hEE);      // junk above the runtime P
      for (Integer i = 0; i < P_MAX; i = i + 1)
         if (fromInteger (i) < fr.p)
            s[i] = (row + fromInteger (i) < fr.h) ? fn_pix (row + fromInteger (i), col) : 0;
      core.put (s, truncate (pack (min (fr.p, fr.h - row))));
      $fwrite (fd, "I %0d %0d\n", f, cyc);
      if (col + 1 == fr.w) begin
         col <= 0;
         row <= row + fr.p;
      end
      else
         col <= col + 1;
   endrule

   rule rl_sink (core.out_valid && ! stall_out);
      core.out_deq;
      $fwrite (fd, "O %0d %0d %h %h\n", f, cyc, core.out_mask, pack (core.out_windows));
   endrule

   rule rl_hold;
      held   <= core.out_valid && stall_out;
      held_w <= core.out_windows;
      held_m <= core.out_mask;
      if (held && (! core.out_valid || pack (held_w) != pack (core.out_windows)
                   || held_m != core.out_mask))
         $fwrite (fd, "X %0d %0d\n", f, cyc);
   endrule

   rule rl_next (st == Run && row >= fr.h && core.idle);
      f  <= f + 1;
      st <= (f + 1 == TB_FRAMES) ? Done : Start;
   endrule

   // Stay on for a while to catch beats that should not exist.
   rule rl_done (st == Done);
      quiet <= quiet + 1;
      if (quiet == 64) begin
         $fwrite (fd, "E\n");
         $fclose (fd);
         $finish (0);
      end
   endrule

   rule rl_timeout (cyc == TB_LIMIT);
      $display ("TIMEOUT frame %0d row %0d col %0d", f, row, col);
      $finish (1);
   endrule
endmodule

endpackage
