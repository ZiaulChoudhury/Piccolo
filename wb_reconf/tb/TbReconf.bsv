package TbReconf;
// Standalone testbench of the reconfigurable mkLine + mkMerge. Adapted from
// wb_area/tb/TbLineMerge.bsv. It runs the frames of tb_config.bsvh one after the
// other and changes K and W between them. It logs the cycle of every strip and
// the cycle and data of every beat. tb/check.py does all checking.

import Vector     :: *;
import merger     :: *;
import linebuffer :: *;
#include "params.bsvh"
#include "tb_config.bsvh"

(* synthesize *)
module mkTbReconf ();
   Line  px <- mkLine;
   Merge mx <- mkMerge;

   Bit#(4)   ks[TB_FRAMES] = TB_K;
   Bit#(12)  ws[TB_FRAMES] = TB_W;
   UInt#(16) ss[TB_FRAMES] = TB_S;
   UInt#(16) xs[TB_FRAMES] = TB_X;     // columns of a last, incomplete sweep

   Reg#(File)      fd    <- mkRegU;
   Reg#(UInt#(3))  st    <- mkReg (0);
   Reg#(UInt#(8))  frame <- mkReg (0);
   Reg#(UInt#(32)) cyc   <- mkReg (0);
   Reg#(UInt#(16)) sweep <- mkReg (0);
   Reg#(UInt#(16)) col   <- mkReg (0);
   Reg#(UInt#(8))  quiet <- mkReg (0);
   Reg#(UInt#(32)) idle  <- mkReg (0);
   Reg#(Bit#(32))  rnd   <- mkReg (32'h1234_5679);

   // The settings, where the CPU wrapper has them.
   Reg#(Bit#(4))   k     <- mkReg (3);
   Reg#(Bit#(12))  w     <- mkReg (2048);
   PulseWire       moved <- mkPulseWireOR;

   (* fire_when_enabled, no_implicit_conditions *)
   rule rl_settings;
      px.configure (k, truncate (w - 1));
      mx.configure (k, truncate (w - 1));
   endrule

   // Asymmetric in row and column, and different for every frame.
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
      sweep <= 0;
      col   <= 0;
      st    <= 2;
   endrule

   rule rl_configure (st == 2);
      k  <= ks[frame];
      w  <= ws[frame];
      st <= 3;
   endrule

   (* fire_when_enabled *)
   rule rl_line_to_merge;
      let d <- px.get;
      mx.put (d);
   endrule

   Bool all_sent = (sweep == ss[frame] && col == xs[frame]);

   rule rl_drive (st == 3 && ! all_sent && ! stall_in);
      Vector#(REPL, Bit#(8)) s = newVector;
      for (Integer i = 0; i < REPL; i = i + 1)
         s[i] = fn_pix (sweep * REPL + fromInteger (i), col);
      px.put (pack (s));
      moved.send;
      $fwrite (fd, "I %0d %0d\n", frame, cyc);
      if (pack (col) == zeroExtend (w - 1)) begin
         col   <= 0;
         sweep <= sweep + 1;
      end
      else
         col <= col + 1;
   endrule

   rule rl_sink (st == 3 && ! stall_out);
      let beat <- mx.get_beat;
      moved.send;
      $fwrite (fd, "O %0d %0d", frame, cyc);
      for (Integer i = 0; i < REPL; i = i + 1)
         $fwrite (fd, " %h", beat[i]);
      $fwrite (fd, "\n");
   endrule

   // Wait for the buffer to empty, then long enough to catch extra beats.
   rule rl_finish (st == 3 && all_sent && px.drained && mx.drained);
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

   rule rl_idle;
      idle <= moved ? 0 : idle + 1;
   endrule

   rule rl_timeout (idle == 5000);
      $display ("TIMEOUT frame %0d sweep %0d col %0d", frame, sweep, col);
      $finish (1);
   endrule
endmodule

endpackage
