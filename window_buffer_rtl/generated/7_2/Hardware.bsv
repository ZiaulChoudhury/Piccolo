package Hardware;
// mkHardware: synthesis top. Same pins for every configuration.
//
// Input: a hybrid cellular automaton with one cell per input bit, plus 32
// unused cells at each end. After d cycles a cell depends on the cells d places
// to its left and right, so away from the ends no input bit is a constant, a
// copy, an inverse or a delay of up to 31 cycles of another one. This is
// checked by gen/check_source.py.
//
// Output: every window bit, every mask bit, out_valid and in_ready reach
// out_sig through a registered XOR tree with at most 36 inputs per stage, which
// is two LUT6 levels. One pixel appears in up to K neighbouring lanes. Lane i
// goes to signature bit ruler(i), the bit that a 4-bit Gray code flips at step
// i. Fewer than 16 consecutive lanes never flip back to the same code, so the
// copies of a pixel cannot cancel in all four signature bits.

import Vector     :: *;
import Core       :: *;
#include "params.bsvh"

function Bool fn_ca_rule (Integer i) = (mod (i * i + div (i, 3), 7) < 3);
function Bool fn_ca_seed (Integer i) = (mod (i * 5 + div (i, 7) * 3 + 1, 11) < 5);

function Integer fn_ruler (Integer i);
   Integer m = mod (i, 16);
   return (mod (m, 2) == 0) ? 0 : ((mod (m, 4) == 1) ? 1 : ((mod (m, 8) == 3) ? 2 : 3));
endfunction

interface Hardware;
   (* always_ready *)
   method Bit#(4) out_sig;
   // cfg_sel: 0 = K, 1 = P, 2 = I_c, 3 = start
   (* always_ready, always_enabled, prefix = "" *)
   method Action cfg ((* port = "cfg_valid" *) Bool     valid,
                      (* port = "cfg_sel" *)   Bit#(2)  sel,
                      (* port = "cfg_data" *)  Bit#(16) data);
endinterface

(* synthesize *)
module mkHardware (Hardware);
   Core core <- mkCore;

   Reg#(Bit#(K_BITS))  cfg_k   <- mkRegU;
   Reg#(Bit#(P_BITS))  cfg_p   <- mkRegU;
   Reg#(Bit#(IC_BITS)) cfg_ic  <- mkRegU;
   Reg#(Bool)          running <- mkReg (False);

   // ---- Source ----
   Bit#(CA_BITS) seed = 0;
   for (Integer i = 0; i < CA_BITS; i = i + 1)
      seed[i] = pack (fn_ca_seed (i));
   Reg#(Bit#(CA_BITS)) ca <- mkReg (seed);

   rule rl_drive (running);
      Bit#(CA_BITS) n = (ca << 1) ^ (ca >> 1);
      for (Integer i = 0; i < CA_BITS; i = i + 1)
         if (fn_ca_rule (i))
            n[i] = n[i] ^ ca[i];
      ca <= n;
      core.put (unpack (truncate (ca >> 32)), cfg_p);
   endrule

   rule rl_sink (core.out_valid);
      core.out_deq;
   endrule

   // ---- Reduction ----
   Vector#(P_MAX, Reg#(Bit#(XOR1)))   x1  <- replicateM (mkRegU);  // 36 window bits each
   Reg#(Bit#(P_MAX))                  m1  <- mkRegU;
   Reg#(Bit#(P_MAX))                  x2  <- mkRegU;               // one parity per lane
   Vector#(4, Reg#(Bit#(XOR3)))       x3  <- replicateM (mkRegU);  // 36 lanes each
   Reg#(Bit#(1))                      vld <- mkRegU;
   Reg#(Bit#(1))                      rdy <- mkRegU;
   Reg#(Bit#(4))                      sig <- mkRegU;

   (* fire_when_enabled, no_implicit_conditions *)
   rule rl_ready;
      rdy <= pack (core.in_ready);
   endrule

   (* fire_when_enabled, no_implicit_conditions *)
   rule rl_reduce;
      vld <= pack (core.out_valid);
      m1  <= core.out_mask;
      for (Integer i = 0; i < P_MAX; i = i + 1) begin
         Bit#(WIN_BITS) w = pack (core.out_windows[i]);
         Bit#(XOR1) t = 0;
         for (Integer j = 0; j < XOR1; j = j + 1) begin
            Bit#(36) chunk = truncate (extend_chunk (w) >> (36 * j));
            t[j] = reduceXor (chunk);
         end
         x1[i] <= t;
      end

      Bit#(P_MAX) lane = 0;
      for (Integer i = 0; i < P_MAX; i = i + 1)
         lane[i] = reduceXor (x1[i]) ^ m1[i];
      x2 <= lane;

      for (Integer q = 0; q < 4; q = q + 1) begin
         Bit#(XOR3) t = 0;
         Integer rank = 0;
         for (Integer i = 0; i < P_MAX; i = i + 1)
            if (fn_ruler (i) == q) begin
               t[rank / 36] = t[rank / 36] ^ x2[i];
               rank = rank + 1;
            end
         x3[q] <= t;
      end

      Bit#(4) s = 0;
      for (Integer q = 0; q < 4; q = q + 1)
         s[q] = reduceXor (x3[q]);
      s[0] = s[0] ^ vld;
      s[1] = s[1] ^ rdy;
      sig <= s;
   endrule

   method Bit#(4) out_sig = sig;

   method Action cfg (Bool valid, Bit#(2) sel, Bit#(16) data);
      if (valid && ! running)
         case (sel)
            0: cfg_k  <= truncate (data);
            1: cfg_p  <= truncate (data);
            2: cfg_ic <= truncate (data);
            3: begin
                  core.start (cfg_k, cfg_p, cfg_ic);
                  running <= True;
               end
         endcase
   endmethod
endmodule

// Pad a window to a whole number of 36-bit chunks.
function Bit#(XOR1_BITS) extend_chunk (Bit#(WIN_BITS) w) = zeroExtend (w);

endpackage
