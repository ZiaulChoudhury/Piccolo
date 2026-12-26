// 9-lane Window-Vector FU. Instantiated inside mkWindowBuffer; Stage2 still
// talks only to WindowBuffer (OP_Stage2_WIN). Canonical row-major lanes:
//   0..8 = p00,p01,p02, p10,p11,p12, p20,p21,p22; lane 4 is center p11.

package WindowVecFU;

export WindowVecFU_IFC (..), mkWindowVecFU;

import Vector :: *;

interface WindowVecFU_IFC;
   method Action           load_raw (Bit #(2) vd, Bit #(256) raw);
   method Action           set_lane (Bit #(2) vd, Bit #(4) lane, Int #(16) val);
   method Bit #(32)        dot (Bit #(2) vs1, Bit #(2) vs2);
   method Bit #(32)        red (Bit #(2) vs1, Bit #(3) op);
   method Bit #(32)        cmp (Bit #(2) vs1, Bit #(4) lane);
   method Bit #(32)        get_lane (Bit #(2) vs1, Bit #(4) lane);
endinterface

typedef Vector #(9, Int #(16)) VWin;

(* synthesize *)
module mkWindowVecFU (WindowVecFU_IFC);

   Vector #(4, Reg #(VWin)) vrf <- replicateM (mkReg (replicate (0)));

   function Int #(16) fn_u8_i16 (Bit #(8) b);
      return unpack (zeroExtend (b));
   endfunction

   // drainQ pack: columns right→left, each top→bottom (9 bytes in raw[71:0]).
   function VWin fn_remap_rowmajor (Bit #(256) raw);
      VWin w = replicate (0);
      w[0] = fn_u8_i16 (raw[55:48]);  // p00
      w[1] = fn_u8_i16 (raw[31:24]);  // p01
      w[2] = fn_u8_i16 (raw[7:0]);    // p02
      w[3] = fn_u8_i16 (raw[63:56]);  // p10
      w[4] = fn_u8_i16 (raw[39:32]);  // p11
      w[5] = fn_u8_i16 (raw[15:8]);   // p12
      w[6] = fn_u8_i16 (raw[71:64]);  // p20
      w[7] = fn_u8_i16 (raw[47:40]);  // p21
      w[8] = fn_u8_i16 (raw[23:16]);  // p22
      return w;
   endfunction

   // 19-node 9-input compare-swap median (Smith / Xilinx XCELL); median in p[4].
   function VWin fn_csw (VWin p, Integer i, Integer j);
      VWin q = p;
      if (p[i] > p[j]) begin
	 q[i] = p[j];
	 q[j] = p[i];
      end
      return q;
   endfunction

   function Int #(16) fn_med9 (VWin a);
      VWin p = a;
      p = fn_csw (p, 1, 2); p = fn_csw (p, 4, 5); p = fn_csw (p, 7, 8);
      p = fn_csw (p, 0, 1); p = fn_csw (p, 3, 4); p = fn_csw (p, 6, 7);
      p = fn_csw (p, 1, 2); p = fn_csw (p, 4, 5); p = fn_csw (p, 7, 8);
      p = fn_csw (p, 0, 3); p = fn_csw (p, 5, 8); p = fn_csw (p, 4, 7);
      p = fn_csw (p, 3, 6); p = fn_csw (p, 1, 4); p = fn_csw (p, 2, 5);
      p = fn_csw (p, 4, 7); p = fn_csw (p, 4, 2); p = fn_csw (p, 6, 4);
      p = fn_csw (p, 4, 2);
      return p[4];
   endfunction

   method Action load_raw (Bit #(2) vd, Bit #(256) raw);
      vrf[vd] <= fn_remap_rowmajor (raw);
   endmethod

   method Action set_lane (Bit #(2) vd, Bit #(4) lane, Int #(16) val);
      if (lane < 9) begin
	 VWin w = vrf[vd];
	 w[lane] = val;
	 vrf[vd] <= w;
      end
   endmethod

   method Bit #(32) dot (Bit #(2) vs1, Bit #(2) vs2);
      VWin a = vrf[vs1];
      VWin b = vrf[vs2];
      Int #(32) acc = 0;
      for (Integer i = 0; i < 9; i = i + 1) begin
	 Int #(32) ai = signExtend (a[i]);
	 Int #(32) bi = signExtend (b[i]);
	 acc = acc + (ai * bi);
      end
      return pack (acc);
   endmethod

   method Bit #(32) red (Bit #(2) vs1, Bit #(3) op);
      VWin a = vrf[vs1];
      Int #(16) mn = a[0];
      Int #(16) mx = a[0];
      Int #(32) sm = 0;
      for (Integer i = 0; i < 9; i = i + 1) begin
	 sm = sm + signExtend (a[i]);
	 if (a[i] < mn) mn = a[i];
	 if (a[i] > mx) mx = a[i];
      end
      if (op == 1)
	 return pack (signExtend (mn));
      else if (op == 2)
	 return pack (signExtend (mx));
      else if (op == 3)
	 return pack (signExtend (fn_med9 (a)));
      else
	 return pack (sm);
   endmethod

   method Bit #(32) cmp (Bit #(2) vs1, Bit #(4) lane);
      VWin a = vrf[vs1];
      Int #(16) refv = (lane < 9) ? a[lane] : 0;
      // Clockwise from NW. Census uses lane=4: 0,1,2,5,8,7,6,3.
      Bit #(8) mask = 0;
      if (a[0] >= refv) mask[0] = 1'b1;
      if (a[1] >= refv) mask[1] = 1'b1;
      if (a[2] >= refv) mask[2] = 1'b1;
      if (a[5] >= refv) mask[3] = 1'b1;
      if (a[8] >= refv) mask[4] = 1'b1;
      if (a[7] >= refv) mask[5] = 1'b1;
      if (a[6] >= refv) mask[6] = 1'b1;
      if (a[3] >= refv) mask[7] = 1'b1;
      return zeroExtend (mask);
   endmethod

   method Bit #(32) get_lane (Bit #(2) vs1, Bit #(4) lane);
      VWin a = vrf[vs1];
      Int #(16) v = (lane < 9) ? a[lane] : 0;
      return pack (signExtend (v));
   endmethod

endmodule

endpackage
