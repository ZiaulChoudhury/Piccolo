// Copyright (c) 2026 — Near_Mem-class window FU for Piccolo
// Stage2 box: mkLine + mkMerge behind win.cfg / win.put / win.get / win.stat

package Window_Box;

export Window_Box_IFC (..), mkWindow_Box;

import FIFOF        :: *;
import ConfigReg    :: *;

import Cur_Cycle  :: *;
import ISA_Decls  :: *;

import linebuffer :: *;
import merger     :: *;
#include "params.bsvh"

interface Window_Box_IFC;
   method Action  req (Bit #(3) f3, WordXL v1, WordXL v2);
   method Bool    valid;
   method WordXL  word;
endinterface

typedef enum {
   WIN_IDLE,
   WIN_CFG_RESET,
   WIN_CFG_WAIT,
   WIN_PUT_WAIT,
   WIN_GET_WAIT,
   WIN_STAT_SNAP,
   WIN_DONE
} WinState deriving (Bits, Eq, FShow);

(* synthesize *)
module mkWindow_Box (Window_Box_IFC);

   Line  px <- mkLine;
   Merge mx <- mkMerge;

   Reg #(WinState)  rg_state     <- mkReg (WIN_IDLE);
   Reg #(Bit #(3))  rg_f3        <- mkRegU;
   Reg #(WordXL)    rg_v1        <- mkRegU;
   Reg #(WordXL)    rg_v2        <- mkRegU;
   Reg #(Bit #(32)) rg_stat_sel  <- mkReg (0);
   Reg #(WordXL)    rg_result    <- mkReg (0);

   Reg #(Bool)      rg_cfg_done  <- mkReg (False);
   Reg #(Bit #(32)) rg_put_count <- mkReg (0);
   Reg #(Bit #(32)) rg_win_count <- mkReg (0);

   FIFOF #(Bit #(72)) f_win <- mkSizedFIFOF (16);
   Reg #(Bool)        rg_hold_valid <- mkReg (False);
   Reg #(Bit #(72))   rg_hold_win   <- mkReg (0);

   Reg #(Bool)      rg_ser_valid <- mkReg (False);
   Reg #(Bit #(72)) rg_ser_win   <- mkReg (0);
   Reg #(Bit #(2))  rg_ser_phase <- mkReg (0);

   // Sticky valid while WIN_DONE (same pattern as MBox STATE_MUL2).
   // One-shot DWire pulses hang Stage2 if it misses the pulse cycle.
   Reg #(Bool)   dw_valid  <- mkDWire (False);
   Reg #(WordXL) dw_result <- mkDWire (?);

   function Bool fn_get_ready;
      return rg_ser_valid || f_win.notEmpty;
   endfunction

   function Action fa_configure;
      action
#if (REPL < KERNL)
	 px.configure (IMG, 1, 1, REPLPADD - KERNL + 1, REPLPADD - KERNL + 1, KERNL - 1);
#else
	 px.configure (IMG, 0, 0, REPL - KERNL + 1, REPLPADD - KERNL + 1, KERNL - 1);
#endif
	 mx.configure (KERNL, KERNL - 1, 3, 0, 0, IMG);
	 px.clear_perf;
	 mx.clear_perf;
	 rg_cfg_done <= True;
      endaction
   endfunction

   function Action fa_soft_reset;
      action
	 px.clean_line;
	 px.clear_perf;
	 mx.clear_perf;
	 rg_put_count   <= 0;
	 rg_win_count   <= 0;
	 rg_cfg_done    <= False;
	 rg_hold_valid  <= False;
	 rg_ser_valid   <= False;
	 rg_ser_phase   <= 0;
	 if (f_win.notEmpty) f_win.clear;
      endaction
   endfunction

   function ActionValue #(Bit #(32)) fav_take_get_chunk;
      actionvalue
	 Bit #(32) rdata = 0;
	 if (rg_ser_valid) begin
	    if (rg_ser_phase == 0) begin
	       rdata = truncate (rg_ser_win);
	       rg_ser_phase <= 1;
	    end
	    else if (rg_ser_phase == 1) begin
	       rdata = truncate (rg_ser_win >> 32);
	       rg_ser_phase <= 2;
	    end
	    else begin
	       rdata = zeroExtend (rg_ser_win [71:64]);
	       rg_ser_valid <= False;
	       rg_ser_phase <= 0;
	    end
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

   // Background data path (same as AXI4_Accel)
   rule rl_line_to_merge;
      let d <- px.get;
      mx.put (d);
   endrule

   rule rl_drain_merge (f_win.notFull && (! rg_hold_valid));
      let d0 <- mx.get_0;
      let d1 <- mx.get_1;
      f_win.enq (truncate (d0));
      rg_hold_win   <= truncate (d1);
      rg_hold_valid <= True;
      rg_win_count  <= rg_win_count + 2;
   endrule

   rule rl_flush_hold (rg_hold_valid && f_win.notFull);
      f_win.enq (rg_hold_win);
      rg_hold_valid <= False;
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
      $display ("%0d: Window_Box: cfg done IMG=%0d K=%0d P=%0d MEMIN=%0d",
		cur_cycle, IMG, KERNL, REPL, MEMIN);
   endrule

   rule rl_put (rg_state == WIN_PUT_WAIT && px.put_ready);
      Bit #(32) lo = truncate (rg_v1);
      Bit #(32) hi = truncate (rg_v2);
#if (MEMIN <= 32)
      px.put (truncate (lo));
#else
      Bit #(MEMIN) strip = { hi [15:0], lo };
      px.put (strip);
#endif
      rg_put_count <= rg_put_count + 1;
      rg_result    <= 0;
      rg_state     <= WIN_DONE;
   endrule

   rule rl_get (rg_state == WIN_GET_WAIT && fn_get_ready);
      let chunk <- fav_take_get_chunk;
      rg_result <= zeroExtend (chunk);
      rg_state  <= WIN_DONE;
   endrule

   // Snapshot counters in a rule (not in method req) to avoid G0095.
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
	 st = 0;
      end
      rg_result <= zeroExtend (st);
      rg_state  <= WIN_DONE;
   endrule

   rule rl_done (rg_state == WIN_DONE);
      dw_valid  <= True;
      dw_result <= rg_result;
   endrule

   method Action req (Bit #(3) f3, WordXL v1, WordXL v2);
      rg_f3 <= f3;
      rg_v1 <= v1;
      rg_v2 <= v2;
      if (f3 == f3_WIN_CFG)
	 rg_state <= WIN_CFG_RESET;
      else if (f3 == f3_WIN_PUT)
	 rg_state <= WIN_PUT_WAIT;
      else if (f3 == f3_WIN_GET)
	 rg_state <= WIN_GET_WAIT;
      else if (f3 == f3_WIN_STAT) begin
	 rg_stat_sel <= truncate (v1);
	 rg_state    <= WIN_STAT_SNAP;
      end
      else begin
	 $display ("%0d: ERROR: Window_Box.req: illegal f3=0x%0h", cur_cycle, f3);
	 rg_result <= 0;
	 rg_state  <= WIN_DONE;
      end
   endmethod

   method Bool   valid = dw_valid;
   method WordXL word  = dw_result;
endmodule

endpackage
