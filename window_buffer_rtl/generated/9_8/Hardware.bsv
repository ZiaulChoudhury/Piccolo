package Hardware;
// mkHardware: synthesis top.  Full-coverage LFSR drive + pipelined XOR reduction.

import Vector::*;
import LFSR::*;
import Core::*;
#include "params.bsvh"

interface Hardware;
    (* always_ready *)
    method Bit#(4) out_sig;
    (* always_ready, always_enabled *)
    method Action cfg_write((* port="cfg_valid" *) Bool valid,
                            (* port="cfg_sel" *) Bit#(2) sel,
                            (* port="cfg_data" *) Bit#(16) data);
endinterface

(* synthesize *)
(* default_clock_osc = "CLK", default_reset = "RST_N" *)
module mkHardware(Hardware);

    // Core instance. keep_hierarchy applied via synth Tcl constraints.
    // BSV's (* synthesize *) on mkCore/mkLine/mkMerge already forces separate modules.
    Core core <- mkCore;

    Reg#(Bit#(K_BITS))  rg_cfg_k  <- mkReg(3);
    Reg#(Bit#(P_BITS))  rg_cfg_p  <- mkReg(1);
    Reg#(Bit#(IC_BITS)) rg_cfg_ic <- mkReg(16);
    Reg#(Bool)          rg_running <- mkReg(False);

    // 2 LFSR(s) to cover 64-bit input
    LFSR#(Bit#(32)) lfsr_0 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_1 <- mkLFSR_32;
    Reg#(Bool) rg_lfsr_init <- mkReg(False);

    // Pipelined XOR reduction output
    Reg#(Bit#(4)) rg_out <- mkReg(0);
    Reg#(Bit#(32)) rg_cycle <- mkReg(0);

    rule rl_cycle;
        rg_cycle <= rg_cycle + 1;
    endrule

    rule rl_drive (rg_running && core.put_ready && rg_lfsr_init);
        lfsr_0.next;
        lfsr_1.next;
        // Concatenate LFSR outputs to form full-width strip
        Bit#(64) raw = {
            lfsr_1.value,
            lfsr_0.value
        };
        Bit#(IN_WIDTH) strip = truncate(raw);
        // nvalid = P (all rows valid for LFSR-driven test)
        core.put(strip, fromInteger(P_MAX));
    endrule

    rule rl_sink (rg_running);
        let result <- core.get_beat;
        match {.data, .vmask, .nv} = result;
        // Fold all output bits (windows + vmask + nv) into 4-bit signature
        // Use lane-dependent rotation to prevent duplicate cancellation
        Bit#(32) acc = 0;
        for (Integer i = 0; i < P_MAX; i = i + 1) begin
            // Rotate window data by i*7 bits (coprime to common widths)
            Bit#(WIN_BITS) w = data[i];
            // XOR-fold win_bits down to 32 bits in chunks
            Bit#(32) fold = 0;
            fold = fold ^ w[31:0];
            fold = fold ^ w[63:32];
            fold = fold ^ w[95:64];
            fold = fold ^ w[127:96];
            fold = fold ^ w[159:128];
            fold = fold ^ w[191:160];
            fold = fold ^ w[223:192];
            fold = fold ^ w[255:224];
            fold = fold ^ w[287:256];
            fold = fold ^ w[319:288];
            fold = fold ^ w[351:320];
            fold = fold ^ w[383:352];
            fold = fold ^ w[415:384];
            fold = fold ^ w[447:416];
            fold = fold ^ w[479:448];
            fold = fold ^ w[511:480];
            fold = fold ^ w[543:512];
            fold = fold ^ w[575:544];
            fold = fold ^ w[607:576];
            fold = fold ^ w[639:608];
            fold = fold ^ zeroExtend(w[647:640]);
            // Mix with lane index to decorrelate overlapping windows
            fold = fold ^ (fold >> fromInteger(i % 31 + 1));
            acc = acc ^ fold;
        end
        // Mix in vmask and nvalid
        acc = acc ^ zeroExtend(vmask);
        acc = acc ^ zeroExtend(nv);
        // Final reduction to 4 bits
        Bit#(4) sig = acc[3:0] ^ acc[7:4] ^ acc[11:8] ^ acc[15:12]
                    ^ acc[19:16] ^ acc[23:20] ^ acc[27:24] ^ acc[31:28];
        rg_out <= sig;
    endrule

    method Bit#(4) out_sig = rg_out;

    method Action cfg_write(Bool valid, Bit#(2) sel, Bit#(16) data);
        if (valid && !rg_running) begin
            case (sel)
                0: rg_cfg_k  <= truncate(data);
                1: rg_cfg_p  <= truncate(data);
                2: rg_cfg_ic <= truncate(data);
                3: begin
                    core.configure(rg_cfg_k, rg_cfg_p, rg_cfg_ic);
                    core.start;
                    rg_running <= True;
                    if (!rg_lfsr_init) begin
                        lfsr_0.seed(32'hace10001);
                        lfsr_1.seed(32'hbf155679);
                        rg_lfsr_init <= True;
                    end
                end
            endcase
        end
    endmethod
endmodule
endpackage
