`timescale 1ns / 1ps
// Runs wb_synth_top. Registers without a reset start as X, so an output that
// depends on one before it is written shows up here.
module smoke_top;
  parameter CYCLES = 12000;
  reg CLK = 0, RST_N = 0;
  wire [3:0] sig;
  wire sig_valid;
  wb_synth_top dut (CLK, RST_N, sig, sig_valid);
  always #2.5 CLK = ~CLK;

  integer n, b, fd, beats = 0, unknown = 0;
  integer toggles [0:3];
  reg [3:0] last;
  initial begin
    fd = $fopen("source.txt", "w");
    for (b = 0; b < 4; b = b + 1) toggles[b] = 0;
    repeat (10) @(negedge CLK);
    RST_N = 1;
    for (n = 0; n < CYCLES; n = n + 1) begin
      @(negedge CLK);
      if (n < 1000) $fwrite(fd, "%h\n", dut.core.in_data);
      if (sig_valid === 1'bx) unknown = unknown + 1;
      if (sig_valid === 1'b1) begin
        beats = beats + 1;
        if (^sig === 1'bx) unknown = unknown + 1;
        for (b = 0; b < 4; b = b + 1)
          if (beats > 1 && sig[b] !== last[b]) toggles[b] = toggles[b] + 1;
        last = sig;
      end
    end
    $fclose(fd);
    $display("SMOKE cycles=%0d beats=%0d unknown=%0d toggles=%0d,%0d,%0d,%0d",
             CYCLES, beats, unknown, toggles[0], toggles[1], toggles[2], toggles[3]);
    $finish;
  end
endmodule
