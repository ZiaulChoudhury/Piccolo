// Smoke test for the generated mkHardware. Expects K, P, IC as parameters.
`timescale 1ns / 1ps
module smoke_hw;
   parameter K  = 3;
   parameter P  = 8;
   parameter IC = 16;

   reg         CLK = 0, RST_N = 0, cfg_valid = 0;
   reg  [1:0]  cfg_sel = 0;
   reg  [15:0] cfg_data = 0;
   wire [3:0]  out_sig;

   mkHardware dut (.CLK(CLK), .RST_N(RST_N), .cfg_valid(cfg_valid), .cfg_sel(cfg_sel),
                   .cfg_data(cfg_data), .out_sig(out_sig));

   always #2.5 CLK = ~CLK;

   integer cyc = 0, first = -1, last_beat = -1, beats = 0, xs = 0, in_band_gaps = 0, i;
   integer toggles [0:3];
   integer window = 0, window_beats = 0;
   reg [3:0] prev;
   wire beat = dut.core.mg.valid;

   task cfg (input [1:0] sel, input [15:0] data);
      begin
         @(negedge CLK); cfg_valid = 1; cfg_sel = sel; cfg_data = data;
         @(negedge CLK); cfg_valid = 0;
      end
   endtask

   always @(posedge CLK) if (RST_N) begin
      cyc = cyc + 1;
      if (beat === 1'b1) begin
         beats = beats + 1;
         if (first < 0) first = cyc;
      end
      // After the first beat has crossed the reduction pipeline
      if (first >= 0 && cyc > first + 6) begin
         if (^out_sig === 1'bx) xs = xs + 1;
         for (i = 0; i < 4; i = i + 1)
            if (out_sig[i] !== prev[i]) toggles[i] = toggles[i] + 1;
      end
      prev = out_sig;
      // Beats over whole sweeps once every sweep emits
      if (cyc > 20 * IC && window < 8 * IC) begin
         window = window + 1;
         if (beat === 1'b1) window_beats = window_beats + 1;
      end
   end

   initial begin
      for (i = 0; i < 4; i = i + 1) toggles[i] = 0;
      repeat (5) @(negedge CLK);
      RST_N = 1;
      cfg (0, K); cfg (1, P); cfg (2, IC); cfg (3, 0);
      repeat (40 * IC) @(negedge CLK);
      $display ("SMOKE K=%0d P=%0d first=%0d beats=%0d x=%0d toggles=%0d,%0d,%0d,%0d sweep8=%0d expected8=%0d",
                K, P, first, beats, xs, toggles[0], toggles[1], toggles[2], toggles[3],
                window_beats, 8 * (IC - K + 1));
      // Lanes map to signature bits 0,1,0,2,0,1,0,3: bit q needs P >= 2**q.
      if (beats > 0 && xs == 0 && window_beats == 8 * (IC - K + 1)
          && toggles[0] > 50 && (P < 2 || toggles[1] > 50)
          && (P < 4 || toggles[2] > 50) && (P < 8 || toggles[3] > 50))
         $display ("SMOKE_PASS");
      else
         $display ("SMOKE_FAIL");
      $finish;
   end
endmodule
