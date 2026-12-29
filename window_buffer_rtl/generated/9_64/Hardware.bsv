package Hardware;
// mkHardware: synthesis top.

import Vector::*;
import LFSR::*;
import FIFOF::*;
import SpecialFIFOs::*;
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
    (* doc = "keep_hierarchy=yes" *)
    Core core <- mkCore;

    Reg#(Bit#(K_BITS))  rg_cfg_k  <- mkReg(3);
    Reg#(Bit#(P_BITS))  rg_cfg_p  <- mkReg(1);
    Reg#(Bit#(IC_BITS)) rg_cfg_ic <- mkReg(16);
    Reg#(Bool)          rg_running <- mkReg(False);

    LFSR#(Bit#(32)) lfsr <- mkLFSR_32;
    Reg#(Bool) rg_lfsr_init <- mkReg(False);
    Reg#(Bit#(4)) rg_out <- mkReg(0);

    Reg#(Bit#(IN_WIDTH)) rg_lfsr_ext <- mkReg(0);

    rule rl_drive (rg_running && core.put_ready && rg_lfsr_init);
        lfsr.next;
        // XOR-fold the LFSR value across IN_WIDTH to get distinct element bits
        Bit#(IN_WIDTH) strip = rg_lfsr_ext ^ zeroExtend(lfsr.value);
        rg_lfsr_ext <= strip;
        core.put(strip);
    endrule

    rule rl_sink (rg_running);
        let result <- core.get_beat;
        match {.data, .vmask} = result;
        Bit#(4) sig = truncate(vmask);
        for (Integer i = 0; i < P_MAX; i = i + 1) begin
            Bit#(4) chunk = truncate(data[i] >> fromInteger(i * 4));
            sig = sig ^ chunk;
        end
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
                        lfsr.seed(32'hACE1);
                        rg_lfsr_init <= True;
                    end
                end
            endcase
        end
    endmethod
endmodule
endpackage
