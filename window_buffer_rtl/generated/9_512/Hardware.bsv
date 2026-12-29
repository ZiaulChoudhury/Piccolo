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

    // 128 LFSR(s) to cover 4096-bit input
    LFSR#(Bit#(32)) lfsr_0 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_1 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_2 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_3 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_4 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_5 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_6 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_7 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_8 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_9 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_10 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_11 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_12 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_13 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_14 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_15 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_16 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_17 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_18 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_19 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_20 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_21 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_22 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_23 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_24 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_25 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_26 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_27 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_28 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_29 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_30 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_31 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_32 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_33 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_34 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_35 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_36 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_37 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_38 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_39 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_40 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_41 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_42 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_43 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_44 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_45 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_46 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_47 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_48 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_49 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_50 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_51 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_52 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_53 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_54 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_55 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_56 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_57 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_58 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_59 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_60 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_61 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_62 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_63 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_64 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_65 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_66 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_67 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_68 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_69 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_70 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_71 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_72 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_73 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_74 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_75 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_76 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_77 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_78 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_79 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_80 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_81 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_82 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_83 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_84 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_85 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_86 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_87 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_88 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_89 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_90 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_91 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_92 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_93 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_94 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_95 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_96 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_97 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_98 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_99 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_100 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_101 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_102 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_103 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_104 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_105 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_106 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_107 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_108 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_109 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_110 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_111 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_112 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_113 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_114 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_115 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_116 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_117 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_118 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_119 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_120 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_121 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_122 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_123 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_124 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_125 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_126 <- mkLFSR_32;
    LFSR#(Bit#(32)) lfsr_127 <- mkLFSR_32;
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
        lfsr_2.next;
        lfsr_3.next;
        lfsr_4.next;
        lfsr_5.next;
        lfsr_6.next;
        lfsr_7.next;
        lfsr_8.next;
        lfsr_9.next;
        lfsr_10.next;
        lfsr_11.next;
        lfsr_12.next;
        lfsr_13.next;
        lfsr_14.next;
        lfsr_15.next;
        lfsr_16.next;
        lfsr_17.next;
        lfsr_18.next;
        lfsr_19.next;
        lfsr_20.next;
        lfsr_21.next;
        lfsr_22.next;
        lfsr_23.next;
        lfsr_24.next;
        lfsr_25.next;
        lfsr_26.next;
        lfsr_27.next;
        lfsr_28.next;
        lfsr_29.next;
        lfsr_30.next;
        lfsr_31.next;
        lfsr_32.next;
        lfsr_33.next;
        lfsr_34.next;
        lfsr_35.next;
        lfsr_36.next;
        lfsr_37.next;
        lfsr_38.next;
        lfsr_39.next;
        lfsr_40.next;
        lfsr_41.next;
        lfsr_42.next;
        lfsr_43.next;
        lfsr_44.next;
        lfsr_45.next;
        lfsr_46.next;
        lfsr_47.next;
        lfsr_48.next;
        lfsr_49.next;
        lfsr_50.next;
        lfsr_51.next;
        lfsr_52.next;
        lfsr_53.next;
        lfsr_54.next;
        lfsr_55.next;
        lfsr_56.next;
        lfsr_57.next;
        lfsr_58.next;
        lfsr_59.next;
        lfsr_60.next;
        lfsr_61.next;
        lfsr_62.next;
        lfsr_63.next;
        lfsr_64.next;
        lfsr_65.next;
        lfsr_66.next;
        lfsr_67.next;
        lfsr_68.next;
        lfsr_69.next;
        lfsr_70.next;
        lfsr_71.next;
        lfsr_72.next;
        lfsr_73.next;
        lfsr_74.next;
        lfsr_75.next;
        lfsr_76.next;
        lfsr_77.next;
        lfsr_78.next;
        lfsr_79.next;
        lfsr_80.next;
        lfsr_81.next;
        lfsr_82.next;
        lfsr_83.next;
        lfsr_84.next;
        lfsr_85.next;
        lfsr_86.next;
        lfsr_87.next;
        lfsr_88.next;
        lfsr_89.next;
        lfsr_90.next;
        lfsr_91.next;
        lfsr_92.next;
        lfsr_93.next;
        lfsr_94.next;
        lfsr_95.next;
        lfsr_96.next;
        lfsr_97.next;
        lfsr_98.next;
        lfsr_99.next;
        lfsr_100.next;
        lfsr_101.next;
        lfsr_102.next;
        lfsr_103.next;
        lfsr_104.next;
        lfsr_105.next;
        lfsr_106.next;
        lfsr_107.next;
        lfsr_108.next;
        lfsr_109.next;
        lfsr_110.next;
        lfsr_111.next;
        lfsr_112.next;
        lfsr_113.next;
        lfsr_114.next;
        lfsr_115.next;
        lfsr_116.next;
        lfsr_117.next;
        lfsr_118.next;
        lfsr_119.next;
        lfsr_120.next;
        lfsr_121.next;
        lfsr_122.next;
        lfsr_123.next;
        lfsr_124.next;
        lfsr_125.next;
        lfsr_126.next;
        lfsr_127.next;
        // Concatenate LFSR outputs to form full-width strip
        Bit#(4096) raw = {
            lfsr_127.value,
            lfsr_126.value,
            lfsr_125.value,
            lfsr_124.value,
            lfsr_123.value,
            lfsr_122.value,
            lfsr_121.value,
            lfsr_120.value,
            lfsr_119.value,
            lfsr_118.value,
            lfsr_117.value,
            lfsr_116.value,
            lfsr_115.value,
            lfsr_114.value,
            lfsr_113.value,
            lfsr_112.value,
            lfsr_111.value,
            lfsr_110.value,
            lfsr_109.value,
            lfsr_108.value,
            lfsr_107.value,
            lfsr_106.value,
            lfsr_105.value,
            lfsr_104.value,
            lfsr_103.value,
            lfsr_102.value,
            lfsr_101.value,
            lfsr_100.value,
            lfsr_99.value,
            lfsr_98.value,
            lfsr_97.value,
            lfsr_96.value,
            lfsr_95.value,
            lfsr_94.value,
            lfsr_93.value,
            lfsr_92.value,
            lfsr_91.value,
            lfsr_90.value,
            lfsr_89.value,
            lfsr_88.value,
            lfsr_87.value,
            lfsr_86.value,
            lfsr_85.value,
            lfsr_84.value,
            lfsr_83.value,
            lfsr_82.value,
            lfsr_81.value,
            lfsr_80.value,
            lfsr_79.value,
            lfsr_78.value,
            lfsr_77.value,
            lfsr_76.value,
            lfsr_75.value,
            lfsr_74.value,
            lfsr_73.value,
            lfsr_72.value,
            lfsr_71.value,
            lfsr_70.value,
            lfsr_69.value,
            lfsr_68.value,
            lfsr_67.value,
            lfsr_66.value,
            lfsr_65.value,
            lfsr_64.value,
            lfsr_63.value,
            lfsr_62.value,
            lfsr_61.value,
            lfsr_60.value,
            lfsr_59.value,
            lfsr_58.value,
            lfsr_57.value,
            lfsr_56.value,
            lfsr_55.value,
            lfsr_54.value,
            lfsr_53.value,
            lfsr_52.value,
            lfsr_51.value,
            lfsr_50.value,
            lfsr_49.value,
            lfsr_48.value,
            lfsr_47.value,
            lfsr_46.value,
            lfsr_45.value,
            lfsr_44.value,
            lfsr_43.value,
            lfsr_42.value,
            lfsr_41.value,
            lfsr_40.value,
            lfsr_39.value,
            lfsr_38.value,
            lfsr_37.value,
            lfsr_36.value,
            lfsr_35.value,
            lfsr_34.value,
            lfsr_33.value,
            lfsr_32.value,
            lfsr_31.value,
            lfsr_30.value,
            lfsr_29.value,
            lfsr_28.value,
            lfsr_27.value,
            lfsr_26.value,
            lfsr_25.value,
            lfsr_24.value,
            lfsr_23.value,
            lfsr_22.value,
            lfsr_21.value,
            lfsr_20.value,
            lfsr_19.value,
            lfsr_18.value,
            lfsr_17.value,
            lfsr_16.value,
            lfsr_15.value,
            lfsr_14.value,
            lfsr_13.value,
            lfsr_12.value,
            lfsr_11.value,
            lfsr_10.value,
            lfsr_9.value,
            lfsr_8.value,
            lfsr_7.value,
            lfsr_6.value,
            lfsr_5.value,
            lfsr_4.value,
            lfsr_3.value,
            lfsr_2.value,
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
        acc = acc ^ truncate(vmask);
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
                        lfsr_2.seed(32'hd149acf1);
                        lfsr_3.seed(32'he37e0369);
                        lfsr_4.seed(32'hf5b259e1);
                        lfsr_5.seed(32'h07e6b059);
                        lfsr_6.seed(32'h1a1b06d1);
                        lfsr_7.seed(32'h2c4f5d49);
                        lfsr_8.seed(32'h3e83b3c1);
                        lfsr_9.seed(32'h50b80a39);
                        lfsr_10.seed(32'h62ec60b1);
                        lfsr_11.seed(32'h7520b729);
                        lfsr_12.seed(32'h87550da1);
                        lfsr_13.seed(32'h99896419);
                        lfsr_14.seed(32'habbdba91);
                        lfsr_15.seed(32'hbdf21109);
                        lfsr_16.seed(32'hd0266781);
                        lfsr_17.seed(32'he25abdf9);
                        lfsr_18.seed(32'hf48f1471);
                        lfsr_19.seed(32'h06c36ae9);
                        lfsr_20.seed(32'h18f7c161);
                        lfsr_21.seed(32'h2b2c17d9);
                        lfsr_22.seed(32'h3d606e51);
                        lfsr_23.seed(32'h4f94c4c9);
                        lfsr_24.seed(32'h61c91b41);
                        lfsr_25.seed(32'h73fd71b9);
                        lfsr_26.seed(32'h8631c831);
                        lfsr_27.seed(32'h98661ea9);
                        lfsr_28.seed(32'haa9a7521);
                        lfsr_29.seed(32'hbccecb99);
                        lfsr_30.seed(32'hcf032211);
                        lfsr_31.seed(32'he1377889);
                        lfsr_32.seed(32'hf36bcf01);
                        lfsr_33.seed(32'h05a02579);
                        lfsr_34.seed(32'h17d47bf1);
                        lfsr_35.seed(32'h2a08d269);
                        lfsr_36.seed(32'h3c3d28e1);
                        lfsr_37.seed(32'h4e717f59);
                        lfsr_38.seed(32'h60a5d5d1);
                        lfsr_39.seed(32'h72da2c49);
                        lfsr_40.seed(32'h850e82c1);
                        lfsr_41.seed(32'h9742d939);
                        lfsr_42.seed(32'ha9772fb1);
                        lfsr_43.seed(32'hbbab8629);
                        lfsr_44.seed(32'hcddfdca1);
                        lfsr_45.seed(32'he0143319);
                        lfsr_46.seed(32'hf2488991);
                        lfsr_47.seed(32'h047ce009);
                        lfsr_48.seed(32'h16b13681);
                        lfsr_49.seed(32'h28e58cf9);
                        lfsr_50.seed(32'h3b19e371);
                        lfsr_51.seed(32'h4d4e39e9);
                        lfsr_52.seed(32'h5f829061);
                        lfsr_53.seed(32'h71b6e6d9);
                        lfsr_54.seed(32'h83eb3d51);
                        lfsr_55.seed(32'h961f93c9);
                        lfsr_56.seed(32'ha853ea41);
                        lfsr_57.seed(32'hba8840b9);
                        lfsr_58.seed(32'hccbc9731);
                        lfsr_59.seed(32'hdef0eda9);
                        lfsr_60.seed(32'hf1254421);
                        lfsr_61.seed(32'h03599a99);
                        lfsr_62.seed(32'h158df111);
                        lfsr_63.seed(32'h27c24789);
                        lfsr_64.seed(32'h39f69e01);
                        lfsr_65.seed(32'h4c2af479);
                        lfsr_66.seed(32'h5e5f4af1);
                        lfsr_67.seed(32'h7093a169);
                        lfsr_68.seed(32'h82c7f7e1);
                        lfsr_69.seed(32'h94fc4e59);
                        lfsr_70.seed(32'ha730a4d1);
                        lfsr_71.seed(32'hb964fb49);
                        lfsr_72.seed(32'hcb9951c1);
                        lfsr_73.seed(32'hddcda839);
                        lfsr_74.seed(32'hf001feb1);
                        lfsr_75.seed(32'h02365529);
                        lfsr_76.seed(32'h146aaba1);
                        lfsr_77.seed(32'h269f0219);
                        lfsr_78.seed(32'h38d35891);
                        lfsr_79.seed(32'h4b07af09);
                        lfsr_80.seed(32'h5d3c0581);
                        lfsr_81.seed(32'h6f705bf9);
                        lfsr_82.seed(32'h81a4b271);
                        lfsr_83.seed(32'h93d908e9);
                        lfsr_84.seed(32'ha60d5f61);
                        lfsr_85.seed(32'hb841b5d9);
                        lfsr_86.seed(32'hca760c51);
                        lfsr_87.seed(32'hdcaa62c9);
                        lfsr_88.seed(32'heedeb941);
                        lfsr_89.seed(32'h01130fb9);
                        lfsr_90.seed(32'h13476631);
                        lfsr_91.seed(32'h257bbca9);
                        lfsr_92.seed(32'h37b01321);
                        lfsr_93.seed(32'h49e46999);
                        lfsr_94.seed(32'h5c18c011);
                        lfsr_95.seed(32'h6e4d1689);
                        lfsr_96.seed(32'h80816d01);
                        lfsr_97.seed(32'h92b5c379);
                        lfsr_98.seed(32'ha4ea19f1);
                        lfsr_99.seed(32'hb71e7069);
                        lfsr_100.seed(32'hc952c6e1);
                        lfsr_101.seed(32'hdb871d59);
                        lfsr_102.seed(32'hedbb73d1);
                        lfsr_103.seed(32'hffefca49);
                        lfsr_104.seed(32'h122420c1);
                        lfsr_105.seed(32'h24587739);
                        lfsr_106.seed(32'h368ccdb1);
                        lfsr_107.seed(32'h48c12429);
                        lfsr_108.seed(32'h5af57aa1);
                        lfsr_109.seed(32'h6d29d119);
                        lfsr_110.seed(32'h7f5e2791);
                        lfsr_111.seed(32'h91927e09);
                        lfsr_112.seed(32'ha3c6d481);
                        lfsr_113.seed(32'hb5fb2af9);
                        lfsr_114.seed(32'hc82f8171);
                        lfsr_115.seed(32'hda63d7e9);
                        lfsr_116.seed(32'hec982e61);
                        lfsr_117.seed(32'hfecc84d9);
                        lfsr_118.seed(32'h1100db51);
                        lfsr_119.seed(32'h233531c9);
                        lfsr_120.seed(32'h35698841);
                        lfsr_121.seed(32'h479ddeb9);
                        lfsr_122.seed(32'h59d23531);
                        lfsr_123.seed(32'h6c068ba9);
                        lfsr_124.seed(32'h7e3ae221);
                        lfsr_125.seed(32'h906f3899);
                        lfsr_126.seed(32'ha2a38f11);
                        lfsr_127.seed(32'hb4d7e589);
                        rg_lfsr_init <= True;
                    end
                end
            endcase
        end
    endmethod
endmodule
endpackage
