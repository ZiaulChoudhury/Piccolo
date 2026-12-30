// Copyright (c) 2026 — Near_Mem-class window FU for Piccolo
// Stage2 box: mkLine + mkMerge behind win.cfg / win.put / win.get / win.stat
//             + win.putptr / win.start (D$ strip fetch via Stage2 sideband)
//             E5c: overlap next D$ beat with current put (depth-2 strip buf)
//             + win.preload (D$ → local SRAM) / win.lstart (SRAM → mkLine)
//
// Note: Piccolo MMU_Cache D$ is strictly 1-outstanding. "Outstanding" on the
// FU side means prefetch into this strip buf while a prior beat is in flight
// at the cache (issued) — depth-2 is the safe client queue on top of that.

package WindowBuffer;

export WindowBuffer_IFC (..), mkWindowBuffer;

import FIFOF        :: *;
import BRAMFIFO     :: *;
import ConfigReg    :: *;
import RegFile      :: *;
import Vector       :: *;

import Cur_Cycle  :: *;
import ISA_Decls  :: *;

import linebuffer :: *;
import merger     :: *;
#include "params.bsvh"

// 64b DRAM beats needed to carry REPL pixels (zero-padded to MEMIN in HW).
#define STRIP_BEATS ((REPL + 7) / 8)

// Cycles between strip puts. Barrel shifters move data every cycle but
// valid tokens only on handshake, so any downstream stall corrupts data.
#ifndef LPACE
#define LPACE (SHIFT + 2)
#endif

// log2 of private strip SRAM depth (64b entries) for win.preload / win.lstart.
#ifndef SRAM_AW
#define SRAM_AW 6
#endif

interface WindowBuffer_IFC;
   method Action  req (Bit #(3) f3, WordXL v1, WordXL v2);
   method Bool    valid;
   method WordXL  word;

   // D$ sideband: Stage2 issues one CACHE_LD per 8B-aligned strip; word64 carries lo|hi
   method Bool    mem_req_valid;
   method WordXL  mem_addr;
   method Action  mem_rsp (Bit #(64) data);
endinterface

typedef enum {
   WIN_IDLE,
   WIN_CFG_RESET,
   WIN_CFG_WAIT,
   WIN_STREAM,       // putptr: fetch||put overlapped (blocking)
   WIN_PRELOAD,      // D$ → local strip SRAM only
   WIN_LSTREAM,      // local SRAM → mkLine (no D$)
   WIN_PUT_WAIT,     // GPR win.put only
   WIN_GET_WAIT,
   WIN_STAT_SNAP,
   WIN_DONE,
   WIN_START_STALL,  // win.start while a stream is still in flight
   WIN_CFG_STALL     // win.cfg while a stream is still in flight
} WinState deriving (Bits, Eq, FShow);

(* synthesize *)
module mkWindowBuffer (WindowBuffer_IFC);

   Line  px <- mkLine;
   Merge mx <- mkMerge;

   Reg #(WinState)  rg_state     <- mkReg (WIN_IDLE);
   Reg #(Bit #(32)) rg_stat_sel  <- mkReg (0);
   Reg #(WordXL)    rg_result    <- mkReg (0);

   Reg #(Bool)      rg_cfg_done  <- mkReg (False);
   Reg #(Bit #(32)) rg_put_count <- mkReg (0);
   Reg #(Bit #(32)) rg_win_count <- mkReg (0);

   // Strip stream (putptr count=1, start count=N, preload, lstart)
   Reg #(WordXL)    rg_base      <- mkReg (0);
   Reg #(Bit #(32)) rg_count     <- mkReg (0);
   Reg #(Bit #(32)) rg_fetch_idx <- mkReg (0);   // next strip index to request from D$
   Reg #(Bit #(32)) rg_put_idx   <- mkReg (0);   // next strip index to put into mkLine
   Reg #(WordXL)    rg_v1        <- mkReg (0);    // GPR put: strip lo
   Reg #(WordXL)    rg_v2        <- mkReg (0);    // GPR put: strip hi

   // Local strip SRAM (2^SRAM_AW × 64b) for win.preload / win.lstart
   RegFile #(Bit #(SRAM_AW), Bit #(64)) rf_sram <- mkRegFileFull;
   Reg #(Bit #(32)) rg_sram_filled <- mkReg (0);

   // Depth-2 strip buf: slot0 = next put, slot1 = prefetch. RWire absorbs D$
   // rsp so one rule can enq+put same cycle without FIFOF port conflicts.
   RWire #(Bit #(64)) rw_mem_rsp <- mkRWire;
   Reg #(Bit #(2))    rg_n       <- mkReg (0);
   Reg #(Bit #(64))   rg_s0      <- mkRegU;
   Reg #(Bit #(64))   rg_s1      <- mkRegU;

   // Pixel windows for small PoCs (IMG<=32). Large matrix uses sumQ only.
   FIFOF #(Bit #(OutBits)) f_win <- mkSizedFIFOF (256);
   // Paper-style ordered window sums (host compares like check.sh).
   FIFOF #(Bit #(32)) sumQ <- mkSizedBRAMFIFOF (65536);

   Reg #(Bit #(OutBits)) rg_pend[32];
   for (Integer i = 0; i < 32; i = i + 1)
      rg_pend[i] <- mkReg (0);
   Reg #(Bit #(6))    rg_pend_n <- mkReg (0);
   Reg #(Bit #(6))    rg_pend_i <- mkReg (0);
   Reg #(UInt #(16))  rg_init_cols <- mkReg (0);
   // Pace puts: BARRELR SHIFT+1 pipe; gap SHIFT+2.
   Reg #(Bit #(5))    rg_lpace     <- mkReg (0);

   // Assemble STRIP_BEATS×64b into one MEMIN put (P>8).
   Reg #(Bit #(MEMIN)) rg_strip_acc <- mkReg (0);
   Reg #(Bit #(4))     rg_strip_n   <- mkReg (0);

   Reg #(Bool)         rg_ser_valid <- mkReg (False);
   Reg #(Bit #(OutBits)) rg_ser_win <- mkReg (0);
   Reg #(Bit #(4))     rg_ser_phase <- mkReg (0);

   // After last stream put: keep counting while line/merge drain outputs,
   // then freeze idle/busy so post-feed software time is not included.
   Reg #(Bool)      rg_feed_closing <- mkReg (False);
   Reg #(Bool)      rg_perf_frozen  <- mkReg (False);
   Wire #(Bool)     dw_fu_drained   <- mkDWire (False);
   PulseWire        pw_lstart_clear <- mkPulseWire;

   // Non-blocking win.start: D$ stream continues after the insn retires.
   Reg #(Bool)      rg_nb_stream    <- mkReg (False);
   Reg #(Bit #(32)) rg_beat_xor     <- mkReg (0);
   Reg #(WordXL)    rg_stall_v1     <- mkReg (0);
   Reg #(WordXL)    rg_stall_v2     <- mkReg (0);
   // Registered copy of D$ request enable (avoids req vs mem_req_valid G0004).
   Reg #(Bool)      rg_dma_req      <- mkReg (False);

   // Sticky valid while WIN_DONE (same pattern as MBox STATE_MUL2).
   Reg #(Bool)   dw_valid  <- mkDWire (False);
   Reg #(WordXL) dw_result <- mkDWire (?);

   function Bool fn_get_ready;
      return rg_ser_valid || f_win.notEmpty;
   endfunction

   function Bool fn_sum_ready;
      return sumQ.notEmpty;
   endfunction

   function Bit #(32) fn_win_sum (Bit #(OutBits) w);
      Bit #(32) s = 0;
      for (Integer i = 0; i < WIN; i = i + 1) begin
	 Bit #(8) pix = truncate (w >> fromInteger (i * 8));
	 s = s + zeroExtend (pix);
      end
      return s;
   endfunction

   function Action fa_strip_put (Bit #(64) data);
      action
#if (STRIP_BEATS <= 1)
#  if (MEMIN <= 32)
	 px.put (truncate (data));
#  elif (MEMIN <= 48)
	 Bit #(32) lo = truncate (data);
	 Bit #(32) hi = truncate (data >> 32);
	 Bit #(MEMIN) strip = { hi [15:0], lo };
	 px.put (strip);
#  else
	 px.put (zeroExtend (data));
#  endif
	 rg_put_count <= rg_put_count + 1;
	 if ((rg_put_count & 32'h7f) == 0)
	    $display ("%0d: WindowBuffer: put#%0d (stream probe)",
		      cur_cycle, rg_put_count + 1);
#else
	 Bit #(10) shamt = { rg_strip_n, 6'b0 };  // strip index * 64
	 Bit #(MEMIN) acc = rg_strip_acc | (zeroExtend (data) << shamt);
	 if (rg_strip_n == fromInteger (STRIP_BEATS - 1)) begin
	    px.put (acc);
	    rg_strip_acc <= 0;
	    rg_strip_n   <= 0;
	    rg_put_count <= rg_put_count + 1;
	    if ((rg_put_count & 32'h7f) == 0)
	       $display ("%0d: WindowBuffer: put#%0d (stream probe)",
			 cur_cycle, rg_put_count + 1);
	 end
	 else begin
	    rg_strip_acc <= acc;
	    rg_strip_n   <= rg_strip_n + 1;
	 end
#endif
      endaction
   endfunction

   function Bool fn_stream_inflight;
      return rg_nb_stream || rg_feed_closing
	 || (rg_state == WIN_STREAM) || (rg_state == WIN_PRELOAD)
	 || (rg_state == WIN_LSTREAM);
   endfunction

   function Action fa_launch_start (WordXL v1, WordXL v2);
      action
	 rg_base      <= v1;
	 rg_count     <= truncate (v2);
	 rg_fetch_idx <= 0;
	 rg_put_idx   <= 0;
	 rg_n         <= 0;
	 rg_lpace     <= 0;
	 rg_beat_xor  <= 0;
	 rg_perf_frozen <= False;
	 $display ("%0d: WindowBuffer: launch start count=%0d feed_closing=%0d",
		   cur_cycle, v2, rg_feed_closing);
	 if (v2 == 0) begin
	    rg_result       <= 0;
	    rg_state        <= WIN_DONE;
	    rg_feed_closing <= True;
	    rg_nb_stream    <= False;
	 end
	 else begin
	    // Instruction completes at once; D$ stream runs on rg_nb_stream.
	    rg_result    <= 0;
	    rg_state     <= WIN_DONE;
	    rg_nb_stream <= True;
	 end
      endaction
   endfunction

   function Action fa_configure;
      action
#if (REPL < KERNL)
	 px.configure (IMG, 1, 1, REPLPADD - KERNL + 1, REPLPADD - KERNL + 1, KERNL - 1);
#else
	 px.configure (IMG, 0, 0, REPL - KERNL + 1, REPLPADD - KERNL + 1, KERNL - 1);
#endif
	 mx.configure (KERNL, KERNL - 1, fromInteger ((2 ** KERNL) - 1), 0, 0, IMG);
	 px.clear_perf;
	 mx.clear_perf;
	 rg_cfg_done <= True;
      endaction
   endfunction

   function Action fa_soft_reset;
      action
	 px.clean_line;
	 mx.clear_state;
	 px.clear_perf;
	 mx.clear_perf;
	 rg_put_count    <= 0;
	 rg_win_count    <= 0;
	 rg_cfg_done     <= False;
	 rg_pend_n       <= 0;
	 rg_pend_i       <= 0;
	 rg_init_cols    <= 0;
	 rg_lpace        <= 0;
	 rg_strip_acc    <= 0;
	 rg_strip_n      <= 0;
	 rg_ser_valid    <= False;
	 rg_ser_phase    <= 0;
	 rg_n            <= 0;
	 rg_feed_closing <= False;
	 rg_perf_frozen     <= False;
	 rg_nb_stream    <= False;
	 rg_beat_xor     <= 0;
	 rg_sram_filled  <= 0;
	 f_win.clear;
	 sumQ.clear;
      endaction
   endfunction

   function ActionValue #(Bit #(32)) fav_take_get_chunk;
      actionvalue
	 Bit #(32) rdata = 0;
	 Integer nchunk = (WIN + 3) / 4;
	 if (rg_ser_valid) begin
	    Bit #(4) ph = rg_ser_phase;
	    Bit #(9) sh = { zeroExtend (ph), 5'b0 };  // ph * 32
	    rdata = truncate (rg_ser_win >> sh);
	    if (ph + 1 >= fromInteger (nchunk)) begin
	       rg_ser_valid <= False;
	       rg_ser_phase <= 0;
	    end
	    else
	       rg_ser_phase <= ph + 1;
	 end
	 else begin
	    let w = f_win.first;
	    f_win.deq;
	    rdata = truncate (w);
	    rg_ser_win   <= w;
	    rg_ser_valid <= True;
	    rg_ser_phase <= 1;
	 end
	 return rdata;
      endactionvalue
   endfunction

   rule rl_line_to_merge;
      let d <- px.get;
      mx.put (d);
   endrule

   // Paper contract: first (IMG-K+1) beats emit REPL1=P-K+1 windows (FILL);
   // later beats emit REPL2=P (STEADY). P<K always emits REPL per beat.
   rule rl_drain_merge (rg_pend_n == 0);
      let beat <- mx.get_beat;
      Bit #(6) n;
#if (REPL < KERNL)
      n = fromInteger (REPL);
#else
      if (rg_init_cols < fromInteger (IMG - KERNL + 1)) begin
	 n = fromInteger (REPL - KERNL + 1);
	 rg_init_cols <= rg_init_cols + 1;
      end
      else
	 n = fromInteger (REPL);
#endif
      for (Integer i = 0; i < REPL; i = i + 1)
	 rg_pend[i] <= beat[i];
      rg_pend_n <= n;
      rg_pend_i <= 0;
   endrule

   rule rl_flush_pend (rg_pend_n != 0 && sumQ.notFull
#if (IMG <= 32)
		       && f_win.notFull
#endif
		       );
      let w = rg_pend[rg_pend_i];
      sumQ.enq (fn_win_sum (w));
#if (IMG <= 32)
      f_win.enq (w);
#endif
      rg_pend_i <= rg_pend_i + 1;
      rg_pend_n <= rg_pend_n - 1;
      rg_win_count <= rg_win_count + 1;
   endrule

   // Freeze mkLine/mkMerge counters once every strip of the feed has left
   // both pipelines and all window sums are queued. Must not read a wire
   // written by rl_line_to_merge, or this rule starves it (deadlock).
   rule rl_drain_probe;
      dw_fu_drained <= (rg_pend_n == 0) && px.drained && mx.drained;
   endrule

   rule rl_freeze_after_feed (rg_feed_closing && dw_fu_drained);
      px.freeze_perf;
      mx.freeze_perf;
      rg_feed_closing <= False;
      rg_perf_frozen  <= True;
      $display ("%0d: WindowBuffer: freeze puts=%0d nb=%0d",
		cur_cycle, rg_put_count, rg_nb_stream);
   endrule

   // Restart FU counters when lstart begins (exclude SW latency before the insn).
   rule rl_lstart_clear_perf (pw_lstart_clear);
      px.clear_perf;
      mx.clear_perf;
      rg_feed_closing <= False;
      rg_perf_frozen     <= False;
   endrule

   rule rl_cfg_reset (rg_state == WIN_CFG_RESET);
      fa_soft_reset;
      rg_state <= WIN_CFG_WAIT;
   endrule

   rule rl_cfg_do (rg_state == WIN_CFG_WAIT && (! rg_cfg_done));
      fa_configure;
   endrule

   rule rl_cfg_done (rg_state == WIN_CFG_WAIT && rg_cfg_done);
      rg_result <= 0;
      rg_state  <= WIN_DONE;
      $display ("%0d: WindowBuffer: cfg done IMG=%0d K=%0d P=%0d MEMIN=%0d",
		cur_cycle, IMG, KERNL, REPL, MEMIN);
   endrule

   // GPR win.put
   rule rl_put (rg_state == WIN_PUT_WAIT && px.put_ready);
      Bit #(32) lo = truncate (rg_v1);
      Bit #(32) hi = truncate (rg_v2);
#if (MEMIN <= 32)
      px.put (truncate (lo));
#elif (MEMIN <= 48)
      Bit #(MEMIN) strip = { hi [15:0], lo };
      px.put (strip);
#else
      Bit #(MEMIN) strip = zeroExtend ({ hi, lo });
      px.put (strip);
#endif
      rg_put_count <= rg_put_count + 1;
      rg_result <= 0;
      rg_state  <= WIN_DONE;
   endrule

   // True when this 64b beat completes a MEMIN strip and needs px.put.
   function Bool fn_beat_needs_put;
#if (STRIP_BEATS <= 1)
      return True;
#else
      return (rg_strip_n == fromInteger (STRIP_BEATS - 1));
#endif
   endfunction

   // One rule: absorb D$ rsp into depth-2 buf and/or put head into mkLine.
   // Blocking putptr uses WIN_STREAM; non-blocking start uses rg_nb_stream
   // so the insn can retire while this rule keeps running.
   rule rl_stream_tick ((rg_state == WIN_STREAM || rg_nb_stream) &&
			(isValid (rw_mem_rsp.wget) ||
			 (rg_n != 0 && (rg_lpace == 0) &&
			  ((! fn_beat_needs_put) || px.put_ready))));
      Bool have_rsp = isValid (rw_mem_rsp.wget);
      Bit #(64) rsp_d = fromMaybe (?, rw_mem_rsp.wget);

      Bit #(2)  n  = rg_n;
      Bit #(64) a  = rg_s0;
      Bit #(64) b  = rg_s1;

      if (have_rsp) begin
	 if (n == 0)
	    a = rsp_d;
	 else
	    b = rsp_d;    // n == 1 (n == 2 must not request)
	 n = n + 1;
	 rg_fetch_idx <= rg_fetch_idx + 1;
	 rg_beat_xor <= rg_beat_xor ^ truncate (rsp_d) ^ truncate (rsp_d >> 32);
      end

      if ((n != 0) && (rg_lpace == 0) &&
	  ((! fn_beat_needs_put) || px.put_ready)) begin
	 fa_strip_put (a);
	 if (fn_beat_needs_put)
	    rg_lpace <= fromInteger (LPACE);
	 a = b;
	 n = n - 1;
	 if (rg_put_idx + 1 < rg_count)
	    rg_put_idx <= rg_put_idx + 1;
	 else begin
	    rg_feed_closing  <= True;
	    rg_perf_frozen   <= False;
	    if (rg_nb_stream)
	       rg_nb_stream <= False;
	    else begin
	       rg_result <= 0;
	       rg_state  <= WIN_DONE;
	    end
	 end
      end

      rg_n  <= n;
      rg_s0 <= a;
      rg_s1 <= b;
   endrule

   rule rl_stream_pace ((rg_state == WIN_STREAM || rg_state == WIN_LSTREAM
			 || rg_nb_stream)
			&& (rg_lpace != 0));
      rg_lpace <= rg_lpace - 1;
   endrule

   // win.preload: D$ beats → local SRAM (no mkLine put).
   rule rl_preload_tick (rg_state == WIN_PRELOAD &&
			 (isValid (rw_mem_rsp.wget) || (rg_n != 0)));
      Bool have_rsp = isValid (rw_mem_rsp.wget);
      Bit #(64) rsp_d = fromMaybe (?, rw_mem_rsp.wget);

      Bit #(2)  n  = rg_n;
      Bit #(64) a  = rg_s0;
      Bit #(64) b  = rg_s1;
      Bit #(32) wr = rg_put_idx;   // write index into SRAM

      if (have_rsp) begin
	 if (n == 0)
	    a = rsp_d;
	 else
	    b = rsp_d;
	 n = n + 1;
	 rg_fetch_idx <= rg_fetch_idx + 1;
      end

      if (n != 0) begin
	 rf_sram.upd (truncate (wr), a);
	 a = b;
	 n = n - 1;
	 if (wr + 1 < rg_count) begin
	    rg_put_idx <= wr + 1;
	 end
	 else begin
	    rg_sram_filled <= rg_count;
	    rg_result      <= 0;
	    rg_state       <= WIN_DONE;
	 end
      end

      rg_n  <= n;
      rg_s0 <= a;
      rg_s1 <= b;
   endrule

   // win.lstart: put from local SRAM, same pace as dstart.
   rule rl_lstream_put (rg_state == WIN_LSTREAM && (rg_lpace == 0) &&
			((! fn_beat_needs_put) || px.put_ready));
      Bit #(32) idx = rg_put_idx;
      Bit #(64) data = rf_sram.sub (truncate (idx));
      fa_strip_put (data);
      if (fn_beat_needs_put)
	 rg_lpace <= fromInteger (LPACE);
      if (idx + 1 < rg_count)
	 rg_put_idx <= idx + 1;
      else begin
	 rg_result       <= 0;
	 rg_state        <= WIN_DONE;
	 rg_feed_closing <= True;
	 rg_perf_frozen     <= False;
      end
   endrule

   rule rl_get (rg_state == WIN_GET_WAIT && fn_get_ready);
      let chunk <- fav_take_get_chunk;
      rg_result <= zeroExtend (chunk);
      rg_state  <= WIN_DONE;
   endrule

   rule rl_stat_snap (rg_state == WIN_STAT_SNAP);
      Bit #(32) sel = rg_stat_sel;
      Bit #(32) st  = 0;
      if (sel == 0) begin
	 if (px.put_ready) st = st | 1;
	 if (fn_get_ready) st = st | 2;
      end
      else if (sel == 1) st = px.busy_cycles;
      else if (sel == 2) st = px.idle_cycles;
      else if (sel == 3) st = px.full_stall_cycles;
      else if (sel == 4) st = mx.busy_cycles;
      else if (sel == 5) st = mx.idle_cycles;
      else if (sel == 6) st = px.put_count;
      else if (sel == 7) st = mx.win_count;
      else if (sel == 8) begin
	 px.clear_perf;
	 mx.clear_perf;
	 rg_feed_closing <= False;
	 rg_perf_frozen     <= False;
	 st = 0;
      end
      else if (sel == 9) begin
	 // pop next paper-style window sum (ordered)
	 if (sumQ.notEmpty) begin
	    st = sumQ.first;
	    sumQ.deq;
	 end
      end
      else if (sel == 10) begin
	 if (sumQ.notEmpty) st = st | 1;
	 if (fn_get_ready)  st = st | 2;
	 st = st | (rg_win_count << 8);
      end
      else if (sel == 11) begin
	 // counters frozen: busy/idle are final for the last feed
	 if (rg_perf_frozen) st = 1;
      end
      else if (sel == 12) begin
	 // Stream launched by win.start has finished putting, and freeze
	 // has fired (line+merge drained). Poll this after a non-blocking start.
	 if (rg_perf_frozen && (! rg_nb_stream)) st = 1;
      end
      else if (sel == 13) begin
	 // Running XOR of every 64b beat delivered through mem_rsp
	 // (lo ^ hi folded to 32b). Cleared at each win.start launch.
	 st = rg_beat_xor;
      end
      rg_result <= zeroExtend (st);
      rg_state  <= WIN_DONE;
   endrule

   rule rl_done (rg_state == WIN_DONE);
      dw_valid  <= True;
      dw_result <= rg_result;
   endrule

   rule rl_start_stall (rg_state == WIN_START_STALL && (! fn_stream_inflight));
      fa_launch_start (rg_stall_v1, rg_stall_v2);
   endrule

   rule rl_dma_req_valid;
      rg_dma_req <= ((rg_state == WIN_STREAM) || (rg_state == WIN_PRELOAD)
		     || rg_nb_stream)
	 && (rg_fetch_idx < rg_count) && (rg_n < 2);
   endrule

   rule rl_cfg_stall (rg_state == WIN_CFG_STALL && (! fn_stream_inflight));
      rg_state <= WIN_CFG_RESET;
   endrule

   method Action req (Bit #(3) f3, WordXL v1, WordXL v2);
      if (f3 == f3_WIN_CFG)
	 // Do not sample stream-inflight here (G0095). Stall one cycle, then
	 // cfg when the previous stream is idle.
	 rg_state <= WIN_CFG_STALL;
      else if (f3 == f3_WIN_PUT) begin
	 rg_v1    <= v1;
	 rg_v2    <= v2;
	 rg_state <= WIN_PUT_WAIT;
      end
      else if (f3 == f3_WIN_PUTPTR) begin
	 rg_base      <= v1;
	 rg_count     <= 1;
	 rg_fetch_idx <= 0;
	 rg_put_idx   <= 0;
	 rg_n         <= 0;
	 rg_state     <= WIN_STREAM;
      end
      else if (f3 == f3_WIN_START) begin
	 // Stall in WIN_START_STALL until the previous stream is idle, then
	 // launch. Always take this path so req() does not read inflight state.
	 rg_stall_v1 <= v1;
	 rg_stall_v2 <= v2;
	 rg_state    <= WIN_START_STALL;
      end
      else if (f3 == f3_WIN_PRELOAD) begin
	 rg_base      <= v1;
	 rg_count     <= truncate (v2);
	 rg_fetch_idx <= 0;
	 rg_put_idx   <= 0;
	 rg_n         <= 0;
	 rg_sram_filled <= 0;
	 if (v2 == 0) begin
	    rg_result <= 0;
	    rg_state  <= WIN_DONE;
	 end
	 else
	    rg_state <= WIN_PRELOAD;
      end
      else if (f3 == f3_WIN_LSTART) begin
	 rg_count   <= truncate (v2);
	 rg_put_idx <= 0;
	 rg_lpace   <= 0;
	 if (v2 == 0) begin
	    rg_result       <= 0;
	    rg_state        <= WIN_DONE;
	    rg_feed_closing <= True;
	    rg_perf_frozen     <= False;
	 end
	 else begin
	    pw_lstart_clear.send;
	    rg_state <= WIN_LSTREAM;
	 end
      end
      else if (f3 == f3_WIN_GET)
	 rg_state <= WIN_GET_WAIT;
      else if (f3 == f3_WIN_STAT) begin
	 rg_stat_sel <= truncate (v1);
	 rg_state    <= WIN_STAT_SNAP;
      end
      else begin
	 $display ("%0d: ERROR: WindowBuffer.req: illegal f3=0x%0h", cur_cycle, f3);
	 rg_result <= 0;
	 rg_state  <= WIN_DONE;
      end
   endmethod

   method Bool   valid = dw_valid;
   method WordXL word  = dw_result;

   method Bool mem_req_valid = rg_dma_req;

   method WordXL mem_addr = rg_base + (rg_fetch_idx << 3);

   method Action mem_rsp (Bit #(64) data);
      rw_mem_rsp.wset (data);
   endmethod
endmodule

endpackage
