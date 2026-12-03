// Copyright (c) 2026 — Window-buffer Piccolo POC
// accel0 MMIO front-end for mkLine + mkMerge.
// Build selects snapshot via CUSTOM_DIRS (params.bsvh): e.g. lb_4x4_k3_p4 or lb_4x4_k3_p2.

package AXI4_Accel;

import FIFOF        :: *;
import GetPut       :: *;
import ClientServer :: *;
import Connectable  :: *;

import Cur_Cycle  :: *;
import Semi_FIFOF :: *;

import AXI4_Types     :: *;
import Fabric_Defs    :: *;
import AXI4_Accel_IFC :: *;

import linebuffer :: *;
import merger     :: *;
#include "params.bsvh"

// Register map (byte offsets from accel0 base)
// 0x00 CTRL    W: bit0 soft reset; bit1 clear_perf
// 0x04 STATUS  R: bit0 put_ready, bit1 get_ready
// 0x08 CFG_K   R
// 0x0C CFG_P   R
// 0x10 CFG_W   R
// 0x18 PUT_LO  W: strip bytes 0..3; triggers put when MEMIN<=32
// 0x1C PUT_HI  W: strip bytes 4..; triggers put when MEMIN>32
// 0x24 GET     R: 32-bit window chunk (3 reads = one 9-byte window)
// 0x28 CTR     R: wrapper PUT count
// 0x2C CSUM    R: debug
// 0x30 WCTR    R: wrapper window count
// 0x34..0x4C   mkLine/mkMerge perf counters

(* synthesize *)
module mkAXI4_Accel (AXI4_Accel_IFC);

   Reg #(Bit #(Wd_Addr)) rg_addr_base <- mkRegU;
   Reg #(Bit #(Wd_Addr)) rg_addr_lim  <- mkRegU;

   Line  px <- mkLine;
   Merge mx <- mkMerge;

   Reg #(Bool)      rg_reset_req <- mkReg (True);
   Reg #(Bool)      rg_cfg_done  <- mkReg (False);
   Reg #(Bit #(32)) rg_put_lo    <- mkReg (0);
   Reg #(Bit #(32)) rg_put_count <- mkReg (0);
   Reg #(Bit #(32)) rg_checksum  <- mkReg (0);
   Reg #(Bit #(32)) rg_win_count <- mkReg (0);

   FIFOF #(Bit #(72)) f_win <- mkSizedFIFOF (16);
   Reg #(Bool)        rg_hold_valid <- mkReg (False);
   Reg #(Bit #(72))   rg_hold_win   <- mkReg (0);

   Reg #(Bool)      rg_ser_valid <- mkReg (False);
   Reg #(Bit #(72)) rg_ser_win   <- mkReg (0);
   Reg #(Bit #(2))  rg_ser_phase <- mkReg (0);

   AXI4_Slave_Xactor_IFC #(Wd_Id, Wd_Addr, Wd_Data, Wd_User)
      slave_xactor <- mkAXI4_Slave_Xactor;

   function Bit #(Wd_Addr) fn_offset (Bit #(Wd_Addr) addr);
      return addr - rg_addr_base;
   endfunction

   function Bit #(32) fn_wdata32 (Fabric_Data wdata, Bit #(Wd_Addr) addr);
      if ((valueOf (Wd_Data) == 64) && (addr [2] == 1))
	 return truncate (wdata >> 32);
      else
	 return truncate (wdata);
   endfunction

   function Fabric_Data fn_rdata_bus (Bit #(32) x, Bit #(Wd_Addr) addr);
      Fabric_Data r = zeroExtend (x);
      if ((valueOf (Wd_Data) == 64) && (addr [2] == 1))
	 r = r << 32;
      return r;
   endfunction

   function Bool fn_get_ready;
      return rg_ser_valid || f_win.notEmpty;
   endfunction

   function Action fa_do_put (Bit #(MEMIN) strip);
      action
	 px.put (strip);
	 rg_put_count <= rg_put_count + 1;
      endaction
   endfunction

   function Action fa_configure;
      action
	 // P < K needs loop_over fill (verified Bluesim for IMG=4,K=3,P=2).
	 // P >= K uses early-window path (IMG=4,K=3,P=4).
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
	 rg_checksum    <= 0;
	 rg_win_count   <= 0;
	 rg_cfg_done    <= False;
	 rg_hold_valid  <= False;
	 rg_ser_valid   <= False;
	 rg_ser_phase   <= 0;
	 if (f_win.notEmpty) f_win.clear;
      endaction
   endfunction

   rule rl_handle_reset (rg_reset_req);
      fa_soft_reset;
      rg_reset_req <= False;
   endrule

   rule rl_do_cfg ((! rg_reset_req) && (! rg_cfg_done));
      fa_configure;
   endrule

   rule rl_line_to_merge;
      let d <- px.get;
      mx.put (d);
   endrule

   rule rl_drain_merge (f_win.notFull && (! rg_hold_valid));
      let beat <- mx.get_beat;
      f_win.enq (truncate (beat[0]));
#if (REPL > 1)
      rg_hold_win   <= truncate (beat[1]);
      rg_hold_valid <= True;
      rg_win_count  <= rg_win_count + 2;
#else
      rg_win_count  <= rg_win_count + 1;
#endif
   endrule

   rule rl_flush_hold (rg_hold_valid && f_win.notFull);
      f_win.enq (rg_hold_win);
      rg_hold_valid <= False;
   endrule

   rule rl_wr;
      let wra <- pop_o (slave_xactor.o_wr_addr);
      let wrd <- pop_o (slave_xactor.o_wr_data);
      let off = fn_offset (wra.awaddr);
      AXI4_Resp rresp = axi4_resp_okay;

      // Offsets in decimal: 'hXX breaks -cpp (C lexer treats ' as char literal).
      if ((wra.awaddr < rg_addr_base) || (wra.awaddr >= rg_addr_lim))
	 rresp = axi4_resp_decerr;
      else if (off == 0) begin
	 Bit #(32) data = fn_wdata32 (wrd.wdata, wra.awaddr);
	 if (data [0] == 1)
	    rg_reset_req <= True;
	 if (data [1] == 1) begin
	    px.clear_perf;
	    mx.clear_perf;
	 end
      end
      else if (off == 24) begin
	 Bit #(32) lo = fn_wdata32 (wrd.wdata, wra.awaddr);
	 rg_put_lo <= lo;
	 rg_checksum <= rg_checksum + lo;
#if (MEMIN <= 32)
	 fa_do_put (truncate (lo));
#endif
      end
      else if (off == 28) begin
	 Bit #(32) hi = fn_wdata32 (wrd.wdata, wra.awaddr);
	 rg_checksum <= rg_checksum + hi;
#if (MEMIN > 32) && (MEMIN <= 48)
	 Bit #(MEMIN) strip = { hi[15:0], rg_put_lo };
	 fa_do_put (strip);
#elif (MEMIN > 48)
	 Bit #(MEMIN) strip = zeroExtend ({ hi, rg_put_lo });
	 fa_do_put (strip);
#endif
	 // MEMIN<=32: HI is ignored (OK) so one software path can always write both
      end
      else
	 rresp = axi4_resp_decerr;

      let wrr = AXI4_Wr_Resp {bid: wra.awid, bresp: rresp, buser: wra.awuser};
      slave_xactor.i_wr_resp.enq (wrr);
   endrule

   rule rl_rd;
      let rda <- pop_o (slave_xactor.o_rd_addr);
      let off = fn_offset (rda.araddr);
      Bit #(32) rdata = 0;
      AXI4_Resp rresp = axi4_resp_okay;

      if ((rda.araddr < rg_addr_base) || (rda.araddr >= rg_addr_lim))
	 rresp = axi4_resp_decerr;
      else if (off == 4) begin
	 Bit #(32) st = 0;
	 if (px.put_ready) st = st | 1;
	 if (fn_get_ready) st = st | 2;
	 rdata = st;
      end
      else if (off == 8)  rdata = KERNL;
      else if (off == 12) rdata = REPL;
      else if (off == 16) rdata = IMG;
      else if (off == 36) begin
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
	       rdata = zeroExtend (rg_ser_win[71:64]);
	       rg_ser_valid <= False;
	       rg_ser_phase <= 0;
	    end
	 end
	 else if (f_win.notEmpty) begin
	    let w = f_win.first;
	    f_win.deq;
	    rdata = truncate (w);
	    rg_ser_win   <= w;
	    rg_ser_valid <= True;
	    rg_ser_phase <= 1;
	 end
	 else
	    rdata = 0;
      end
      else if (off == 40) rdata = rg_put_count;
      else if (off == 44) rdata = rg_checksum;
      else if (off == 48) rdata = rg_win_count;
      else if (off == 52) rdata = px.busy_cycles;
      else if (off == 56) rdata = px.idle_cycles;
      else if (off == 60) rdata = px.full_stall_cycles;
      else if (off == 64) rdata = mx.busy_cycles;
      else if (off == 68) rdata = mx.idle_cycles;
      else if (off == 72) rdata = px.put_count;
      else if (off == 76) rdata = mx.win_count;
      else
	 rresp = axi4_resp_decerr;

      let rdr = AXI4_Rd_Data {rid:   rda.arid,
			      rdata: fn_rdata_bus (rdata, rda.araddr),
			      rresp: rresp,
			      rlast: True,
			      ruser: rda.aruser};
      slave_xactor.i_rd_data.enq (rdr);
   endrule

   method Action init (Bit #(Wd_Id) axi4_id,
		       Bit #(Wd_Addr) addr_base,
		       Bit #(Wd_Addr) addr_lim);
      rg_addr_base <= addr_base;
      rg_addr_lim  <= addr_lim;
      slave_xactor.reset;
      rg_reset_req <= True;
      $display ("Window_Accel (mkLine+mkMerge): map 0x%0h .. 0x%0h  IMG=%0d K=%0d P=%0d MEMIN=%0d",
		addr_base, addr_lim, IMG, KERNL, REPL, MEMIN);
   endmethod

   interface slave = slave_xactor.axi_side;
   method Bool interrupt_req = False;
   interface master = dummy_AXI4_Master_ifc;
endmodule

endpackage
