// Standalone mkLine + mkMerge pipeline TB (no CPU, no D$).
// Always-ready driver and consumer; records unconstrained cycle counters
// and checks window count + bit-exact golden windows.
//
// WIDTH is IMG from params.bsvh. HEIGHT defaults to IMG; override with
//   -DHEIGHT=<H>  (and feed ceil(H/P) bands, padding the last band).

package TbLineMerge;

import Vector     :: *;
import linebuffer :: *;
import merger     :: *;
#include "params.bsvh"

#ifndef HEIGHT
#define HEIGHT IMG
#endif

#define WIDTH  IMG
#define NBAND  (((HEIGHT) + (REPL) - 1) / (REPL))
#define NIN    ((NBAND) * (WIDTH))
#define NCOL   ((WIDTH) - (KERNL) + 1)
#define NROW   ((HEIGHT) - (KERNL) + 1)
#define NWIN   ((NROW) * (NCOL))
#define REPL1  ((REPL) - (KERNL) + 1)
#define NOUTB  ((NBAND) * (NCOL))

(* synthesize *)
module mkTbLineMerge ();

   Line  px <- mkLine;
   Merge mx <- mkMerge;

   Reg #(Bool)       rg_cfg      <- mkReg (False);
   Reg #(Bool)       rg_run      <- mkReg (False);
   Reg #(Bool)       rg_done     <- mkReg (False);
   Reg #(UInt #(32)) rg_cyc      <- mkReg (0);

   Reg #(UInt #(16)) rg_band     <- mkReg (0);
   Reg #(UInt #(16)) rg_col      <- mkReg (0);
   Reg #(UInt #(32)) rg_nin      <- mkReg (0);

   Reg #(UInt #(32)) rg_t_start  <- mkReg (0);
   Reg #(UInt #(32)) rg_t_last   <- mkReg (0);
   Reg #(UInt #(32)) rg_t_first  <- mkReg (0);
   Reg #(UInt #(32)) rg_t_end    <- mkReg (0);
   Reg #(Bool)       rg_seen_in  <- mkReg (False);
   Reg #(Bool)       rg_seen_out <- mkReg (False);

   Reg #(UInt #(32)) rg_t_valid  <- mkReg (0);
   Reg #(UInt #(32)) rg_t_stall  <- mkReg (0);
   Reg #(UInt #(32)) rg_wins     <- mkReg (0);
   Reg #(UInt #(32)) rg_beats    <- mkReg (0);
   Reg #(UInt #(32)) rg_mism     <- mkReg (0);
   Reg #(UInt #(32)) rg_sum_acc  <- mkReg (0);
   Reg #(UInt #(32)) rg_ii_max   <- mkReg (0);
   Reg #(UInt #(32)) rg_ii_ss    <- mkReg (0);
   Reg #(UInt #(32)) rg_last_out <- mkReg (0);
   Reg #(UInt #(16)) rg_last_grp <- mkReg (0);

   function Bit #(8) fn_pix (UInt #(16) r, UInt #(16) c);
      UInt #(32) v = (zeroExtend (r) + 1) * (zeroExtend (c) + 1);
      return truncate (pack (v % 100));
   endfunction

   function Bit #(MEMIN) fn_strip (UInt #(16) band, UInt #(16) col);
      Vector #(REPLPADD, Bit #(8)) v = replicate (0);
      for (Integer i = 0; i < REPL; i = i + 1) begin
	 UInt #(16) row = band * fromInteger (REPL) + fromInteger (i);
	 if (row < fromInteger (HEIGHT))
	    v[i] = fn_pix (row, col);
      end
      return pack (v);
   endfunction

   function Bit #(8) fn_win_byte (Bit #(OutBits) w, Integer p);
      return truncate (w >> fromInteger (p * 8));
   endfunction

   // Valid output rows covered by this band (FILL then STEADY), clipped to NROW.
   function UInt #(16) fn_nvalid (UInt #(16) grp);
      UInt #(16) start = (grp == 0) ? 0
		       : fromInteger (REPL1) + (grp - 1) * fromInteger (REPL);
      UInt #(16) want  = (grp == 0) ? fromInteger (REPL1) : fromInteger (REPL);
      UInt #(16) nr    = fromInteger (NROW);
      if (start >= nr)
	 return 0;
      else if (start + want > nr)
	 return nr - start;
      else
	 return want;
   endfunction

   function UInt #(16) fn_wr0 (UInt #(16) grp);
      if (grp == 0)
	 return 0;
      else
	 return fromInteger (REPL1) + (grp - 1) * fromInteger (REPL);
   endfunction

   rule rl_tick;
      rg_cyc <= rg_cyc + 1;
   endrule

   rule rl_cfg (! rg_cfg);
      px.configure (fromInteger (WIDTH), 0, 0,
		    fromInteger (REPL - KERNL + 1),
		    fromInteger (REPLPADD - KERNL + 1),
		    fromInteger (KERNL - 1));
      mx.configure (fromInteger (KERNL), fromInteger (KERNL - 1),
		    fromInteger ((2 ** KERNL) - 1), 0, 0, fromInteger (WIDTH));
      px.clear_perf;
      mx.clear_perf;
      rg_cfg <= True;
      rg_run <= True;
      $display ("TB cfg W=%0d H=%0d K=%0d P=%0d NIN=%0d NWIN=%0d NBAND=%0d",
		WIDTH, HEIGHT, KERNL, REPL, NIN, NWIN, NBAND);
   endrule

   rule rl_line_to_merge (rg_cfg);
      let d <- px.get;
      mx.put (d);
   endrule

   rule rl_drive (rg_run && (rg_nin < fromInteger (NIN)) && px.put_ready);
      UInt #(32) t = rg_cyc;
      px.put (fn_strip (rg_band, rg_col));
      if (! rg_seen_in) begin
	 rg_t_start <= t;
	 rg_seen_in <= True;
      end
      if (rg_nin + 1 == fromInteger (NIN))
	 rg_t_last <= t;
      rg_nin <= rg_nin + 1;
      if (rg_col + 1 == fromInteger (WIDTH)) begin
	 rg_col  <= 0;
	 rg_band <= rg_band + 1;
      end
      else
	 rg_col <= rg_col + 1;
   endrule

   rule rl_in_stall (rg_run && rg_seen_in && (rg_nin < fromInteger (NIN))
		     && (! px.put_ready));
      rg_t_stall <= rg_t_stall + 1;
   endrule

   rule rl_sink (rg_cfg);
      let beat <- mx.get_beat;
      UInt #(32) t = rg_cyc;
      UInt #(32) b = rg_beats;
      UInt #(16) grp = truncate (b / fromInteger (NCOL));
      UInt #(16) wc  = truncate (b % fromInteger (NCOL));
      UInt #(16) nvalid = fn_nvalid (grp);
      UInt #(16) wr0 = fn_wr0 (grp);

      if (! rg_seen_out) begin
	 rg_t_first  <= t;
	 rg_seen_out <= True;
      end
      else begin
	 UInt #(32) gap = t - rg_last_out;
	 if (gap > rg_ii_max)
	    rg_ii_max <= gap;
	 // Steady-state II: first intra-band gap after warmup.
	 if ((rg_ii_ss == 0) && (grp == rg_last_grp) && (wc != 0))
	    rg_ii_ss <= gap;
      end
      rg_last_out <= t;
      rg_last_grp <= grp;
      rg_t_end    <= t;
      rg_t_valid  <= rg_t_valid + 1;
      rg_beats    <= b + 1;

      UInt #(32) mism = rg_mism;
      UInt #(32) wins = rg_wins;
      UInt #(32) sacc = rg_sum_acc;
      for (Integer i = 0; i < REPL; i = i + 1) begin
	 if (fromInteger (i) < nvalid) begin
	    Bit #(OutBits) w = beat[i];
	    UInt #(16) wr = wr0 + fromInteger (i);
	    UInt #(32) wsum = 0;
	    Bool bad = False;
	    for (Integer p = 0; p < WIN; p = p + 1) begin
	       Integer col_off = KERNL - 1 - (p / KERNL);
	       Integer row_off = p % KERNL;
	       Bit #(8) exp = fn_pix (wr + fromInteger (row_off),
				      wc + fromInteger (col_off));
	       Bit #(8) got = fn_win_byte (w, p);
	       wsum = wsum + unpack (zeroExtend (got));
	       if (got != exp)
		  bad = True;
	    end
	    sacc = sacc + wsum;
	    wins = wins + 1;
	    if (bad) begin
	       mism = mism + 1;
	       if (mism <= 4)
		  $display ("MISMATCH wr=%0d wc=%0d lane=%0d beat=%0d",
			    wr, wc, i, b);
	    end
	 end
      end
      rg_mism    <= mism;
      rg_wins    <= wins;
      rg_sum_acc <= sacc;

      if (b + 1 == fromInteger (NOUTB)) begin
	 rg_run  <= False;
	 rg_done <= True;
      end
   endrule

   rule rl_report (rg_done);
      UInt #(32) t_total = rg_t_end - rg_t_start + 1;
      UInt #(32) t_warm  = rg_t_first - rg_t_start;
      UInt #(32) t_tail  = rg_t_end - rg_t_last;
      UInt #(32) ii_milli = (rg_t_valid == 0) ? 0
			  : (t_total * 1000) / rg_t_valid;
      UInt #(32) eta_milli = (t_total == 0) ? 0
			   : (rg_t_valid * 1000) / t_total;
      Bool pass = (rg_wins == fromInteger (NWIN)) && (rg_mism == 0)
		  && (rg_nin == fromInteger (NIN))
		  && (rg_beats == fromInteger (NOUTB));
      $display ("TB_RESULT W=%0d H=%0d K=%0d P=%0d N_in=%0d T_total=%0d T_valid=%0d T_in_stall=%0d T_warmup=%0d T_tail=%0d t_start=%0d t_last_in=%0d t_first_out=%0d t_end=%0d wins=%0d beats=%0d mism=%0d sum=%0d II_ss=%0d II_milli=%0d II_max=%0d eta_milli=%0d %s",
		WIDTH, HEIGHT, KERNL, REPL,
		rg_nin, t_total, rg_t_valid, rg_t_stall, t_warm, t_tail,
		rg_t_start, rg_t_last, rg_t_first, rg_t_end,
		rg_wins, rg_beats, rg_mism, rg_sum_acc,
		rg_ii_ss, ii_milli, rg_ii_max, eta_milli,
		pass ? "PASS" : "FAIL");
      if (pass)
	 $finish (0);
      else
	 $finish (1);
   endrule

   rule rl_timeout (rg_cyc > fromInteger (NIN * 32 + 4096));
      $display ("TB_TIMEOUT W=%0d H=%0d K=%0d nin=%0d beats=%0d wins=%0d mism=%0d",
		WIDTH, HEIGHT, KERNL, rg_nin, rg_beats, rg_wins, rg_mism);
      $finish (1);
   endrule

endmodule

endpackage
