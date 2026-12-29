// Standalone mkLine + mkMerge pipeline TB (no CPU, no D$).
// The driver offers one strip every cycle until the frame is in; the sink
// accepts every output beat on the cycle it appears. Settings come from
// `gen_lb_snapshot.py --tb`. Every output beat is written to dump.txt and
// checked against the software reference in tb_line_merge_suite.py.

package TbLineMerge;

import Vector     :: *;
import linebuffer :: *;
import merger     :: *;
#include "params.bsvh"

#define WIDTH  IMG
#define HEIGHT TB_HEIGHT
#define NBAND  (((HEIGHT) + (REPL) - 1) / (REPL))
#define NIN    ((NBAND) * (WIDTH))
#define NFILL  ((TB_FILL_SWEEPS) * (WIDTH))
#define NLINK  ((NIN) - (NFILL))
#define NCOL   ((WIDTH) - (KERNL) + 1)
#define NROW   ((HEIGHT) - (KERNL) + 1)
#define NWIN   ((NROW) * (NCOL))
#define NOUTB  (((NBAND) - (TB_FILL_SWEEPS)) * (NCOL))

typedef TMul #(TMul #(KERNL, KERNL), 8) WinBits;

(* synthesize *)
module mkTbLineMerge ();

   Line  px <- mkLine;
   Merge mx <- mkMerge;

   Reg #(File)       rg_fd       <- mkRegU;
   Reg #(Bool)       rg_cfg      <- mkReg (False);
   Reg #(Bool)       rg_done     <- mkReg (False);
   Reg #(UInt #(32)) rg_drain    <- mkReg (0);
   Reg #(UInt #(32)) rg_cyc      <- mkReg (0);

   Reg #(UInt #(16)) rg_row      <- mkReg (0);
   Reg #(UInt #(16)) rg_col      <- mkReg (0);
   Reg #(UInt #(32)) rg_nin      <- mkReg (0);
   Reg #(UInt #(32)) rg_offer    <- mkReg (0);
   Reg #(UInt #(32)) rg_nlink    <- mkReg (0);

   Reg #(UInt #(32)) rg_t_start  <- mkReg (0);
   Reg #(UInt #(32)) rg_t_last   <- mkReg (0);
   Reg #(UInt #(32)) rg_t_fill   <- mkReg (0);  // cycles spent offering fill-sweep strips
   Reg #(UInt #(32)) rg_t_first  <- mkReg (0);
   Reg #(UInt #(32)) rg_t_end    <- mkReg (0);
   Reg #(Bool)       rg_seen_in  <- mkReg (False);
   Reg #(Bool)       rg_seen_out <- mkReg (False);

   Reg #(UInt #(16)) rg_wrow     <- mkReg (0);
   Reg #(UInt #(16)) rg_wcol     <- mkReg (0);
   Reg #(UInt #(16)) rg_lanes    <- mkReg (fromInteger (TB_FIRST_LANES));
   Reg #(UInt #(32)) rg_t_active <- mkReg (0);
   Reg #(UInt #(32)) rg_t_refill <- mkReg (0);
   Reg #(UInt #(32)) rg_refill0  <- mkReg (0);
   Reg #(Bool)       rg_band0    <- mkReg (True);
   Reg #(UInt #(32)) rg_t_other  <- mkReg (0);
   Reg #(UInt #(32)) rg_wins     <- mkReg (0);
   Reg #(UInt #(32)) rg_peak     <- mkReg (0);
   Reg #(UInt #(32)) rg_extra    <- mkReg (0);
   Reg #(UInt #(32)) rg_ii_min   <- mkReg (0);
   Reg #(UInt #(32)) rg_ii_max   <- mkReg (0);
   Reg #(UInt #(32)) rg_ii_sum   <- mkReg (0);
   Reg #(UInt #(32)) rg_ii_n     <- mkReg (0);
   Reg #(UInt #(32)) rg_gap_max  <- mkReg (0);

   // Perf counters sampled on the cycle after t_end, so they cover [t_start, t_end].
   Reg #(Bit #(32))  rg_lbusy    <- mkReg (0);
   Reg #(Bit #(32))  rg_lidle    <- mkReg (0);
   Reg #(Bit #(32))  rg_mbusy    <- mkReg (0);
   Reg #(Bit #(32))  rg_midle    <- mkReg (0);

   // Asymmetric 8-bit pattern; mirrored in tb_line_merge_suite.py.
   function Bit #(8) fn_pix (UInt #(16) r, UInt #(16) c);
      Bit #(16) rr = pack (r);
      Bit #(16) cc = pack (c);
      Bit #(16) a = (rr << 4) + (rr << 1) + rr + (rr >> 3);
      Bit #(16) b = (cc << 3) + (cc << 1) + cc + (cc >> 5);
      return truncate (a ^ (b + (rr << 2)));
   endfunction

   function Bit #(MEMIN) fn_strip (UInt #(16) row0, UInt #(16) col);
      Vector #(REPLPADD, Bit #(8)) v = replicate (0);
      for (Integer i = 0; i < REPL; i = i + 1) begin
	 UInt #(16) row = row0 + fromInteger (i);
	 if (row < fromInteger (HEIGHT))
	    v[i] = fn_pix (row, col);
      end
      return pack (v);
   endfunction

   rule rl_tick;
      rg_cyc <= rg_cyc + 1;
   endrule

   rule rl_cfg (! rg_cfg);
      let fd <- $fopen ("dump.txt", "w");
      rg_fd <= fd;
      px.configure (fromInteger (WIDTH), fromInteger (TB_LOOP),
		    fromInteger (TB_S1), fromInteger (TB_S2),
		    fromInteger (TB_S3), fromInteger (TB_S4));
      mx.configure (fromInteger (KERNL), fromInteger (KERNL - 1),
		    fromInteger ((2 ** KERNL) - 1), 0, 0, fromInteger (WIDTH));
      px.clear_perf;
      mx.clear_perf;
      rg_cfg <= True;
      $display ("TB_CFG W=%0d H=%0d K=%0d P=%0d loop_over=%0d s1=%0d s2=%0d s3=%0d s4=%0d fill_sweeps=%0d bands=%0d exp_in=%0d exp_beats=%0d exp_wins=%0d",
		WIDTH, HEIGHT, KERNL, REPL, TB_LOOP, TB_S1, TB_S2, TB_S3, TB_S4,
		TB_FILL_SWEEPS, NBAND, NIN, NOUTB, NWIN);
   endrule

   rule rl_line_to_merge (rg_cfg);
      let d <- px.get;
      mx.put (d);
      rg_nlink <= rg_nlink + 1;
   endrule

   // One strip is offered on every cycle while input remains.
   rule rl_offer (rg_cfg && (rg_nin < fromInteger (NIN)));
      rg_offer <= rg_offer + 1;
      if (rg_seen_in || px.put_ready) begin
#if NFILL > 0
	 if (rg_nin < fromInteger (NFILL))
	    rg_t_fill <= rg_t_fill + 1;
#endif
      end
   endrule

   rule rl_drive (rg_cfg && (rg_nin < fromInteger (NIN)) && px.put_ready);
      UInt #(32) t = rg_cyc;
      px.put (fn_strip (rg_row, rg_col));
      if (! rg_seen_in) begin
	 rg_t_start <= t;
	 rg_seen_in <= True;
      end
      rg_t_last <= t;
      rg_nin    <= rg_nin + 1;
      if (rg_col + 1 == fromInteger (WIDTH)) begin
	 rg_col <= 0;
	 rg_row <= rg_row + fromInteger (REPL);
      end
      else
	 rg_col <= rg_col + 1;
   endrule

   rule rl_sink (rg_cfg);
      let beat <- mx.get_beat;
      Vector #(REPL, Bit #(WinBits)) d = newVector;
      for (Integer i = 0; i < REPL; i = i + 1)
	 d[i] = truncate (beat[i]);
      $fwrite (rg_fd, "%h\n", pack (d));

      if (rg_done)
	 rg_extra <= rg_extra + 1;
      else begin
	 UInt #(32) t = rg_cyc;
	 if (! rg_seen_out) begin
	    rg_t_first  <= t;
	    rg_seen_out <= True;
	 end
	 else begin
	    UInt #(32) gap = t - rg_t_end;
	    if (rg_wcol == 0) begin
	       rg_t_refill <= rg_t_refill + gap - 1;
	       if (rg_band0) rg_refill0 <= gap - 1;
	       rg_band0 <= False;
	       if (gap - 1 > rg_gap_max)
		  rg_gap_max <= gap - 1;
	    end
	    else begin
	       rg_t_other <= rg_t_other + gap - 1;
	       rg_ii_sum  <= rg_ii_sum + gap;
	       rg_ii_n    <= rg_ii_n + 1;
	       if (rg_ii_n == 0 || gap < rg_ii_min) rg_ii_min <= gap;
	       if (gap > rg_ii_max) rg_ii_max <= gap;
	    end
	 end
	 rg_t_end    <= t;
	 rg_t_active <= rg_t_active + 1;
	 rg_peak     <= rg_peak + fromInteger (REPL);

	 UInt #(16) left = fromInteger (NROW) - rg_wrow;
	 rg_wins <= rg_wins + zeroExtend ((left < rg_lanes) ? left : rg_lanes);

	 if (rg_wcol + 1 == fromInteger (NCOL)) begin
	    rg_wcol  <= 0;
	    rg_wrow  <= rg_wrow + rg_lanes;
	    rg_lanes <= fromInteger (REPL);
	 end
	 else
	    rg_wcol <= rg_wcol + 1;

	 if (rg_t_active + 1 == fromInteger (NOUTB))
	    rg_done <= True;
      end
   endrule

   rule rl_drain (rg_done && rg_drain < 64);
      if (rg_drain == 0) begin
	 rg_lbusy <= px.busy_cycles;
	 rg_lidle <= px.idle_cycles;
	 rg_mbusy <= mx.busy_cycles;
	 rg_midle <= mx.idle_cycles;
      end
      rg_drain <= rg_drain + 1;
   endrule

   rule rl_report (rg_drain == 64);
      UInt #(32) t_total = rg_t_end - rg_t_start + 1;
      UInt #(32) t_warm  = rg_t_first - rg_t_start;
      UInt #(32) t_fill  = rg_t_fill;
      Bool ok = (rg_wins == fromInteger (NWIN)) && (rg_nin == fromInteger (NIN))
		&& (rg_nlink == fromInteger (NLINK)) && (rg_extra == 0)
		&& (unpack (px.put_count) == rg_nin)
		&& (unpack (mx.win_count) == rg_t_active)
		&& (t_total == rg_t_active + t_warm + rg_t_refill + rg_t_other);
      $display ("TB_RESULT W=%0d H=%0d K=%0d P=%0d in_offered=%0d in_accepted=%0d T_total=%0d T_active=%0d T_warmup=%0d T_fill=%0d T_lat=%0d T_refill=%0d T_other=%0d II_min=%0d II_max=%0d II_sum=%0d II_n=%0d refill_first=%0d refill_max=%0d wins=%0d peak_wins=%0d line_busy=%0d line_idle=%0d merge_busy=%0d merge_idle=%0d T_tail=%0d t_start=%0d t_last_in=%0d t_first_out=%0d t_end=%0d rtl_ok=%0d",
		WIDTH, HEIGHT, KERNL, REPL, rg_offer, rg_nin,
		t_total, rg_t_active, t_warm, t_fill, t_warm - t_fill, rg_t_refill, rg_t_other,
		rg_ii_min, rg_ii_max, rg_ii_sum, rg_ii_n, rg_refill0, rg_gap_max,
		rg_wins, rg_peak, rg_lbusy, rg_lidle, rg_mbusy, rg_midle,
		rg_t_end - rg_t_last, rg_t_start, rg_t_last, rg_t_first, rg_t_end,
		ok ? 1 : 0);
      $fclose (rg_fd);
      $finish (0);
   endrule

   rule rl_timeout (rg_cyc > fromInteger (NIN * 16 + 4096));
      $display ("TB_TIMEOUT W=%0d H=%0d K=%0d P=%0d in_accepted=%0d link=%0d T_active=%0d",
		WIDTH, HEIGHT, KERNL, REPL, rg_nin, rg_nlink, rg_t_active);
      $finish (1);
   endrule

endmodule

endpackage
