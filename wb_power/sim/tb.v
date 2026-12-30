`timescale 1ns/1ps
// Clock, reset and marker watch for one power run. make_sim.py fills in the marker word.
module main;
  reg CLK = 1'b0;
  reg RST_N = 1'b0;
  integer cycle = 0, state = 0, t_start = 0, fd;
  wire [63:0]  word = top.soc_top.mem0_controller.rg_cached_raw_mem_addr;
  wire [31:0]  mark = top.soc_top.mem0_controller.rg_cached_raw_mem_word[31:0];

  mkTop_HW_Side top(.CLK(CLK), .RST_N(RST_N));

  always #5 CLK = ~CLK;                 // 10 ns period
  initial begin
    // After the 100 ns global reset of glbl, and while CLK is high: mkTop_HW_Side sets
    // up its tohost watch at the falling edge before the first active rising edge.
    #198 RST_N = 1'b1;
  end

  always @(negedge CLK) begin
    cycle = cycle + 1;
    if (RST_N && word === MARKER_WORD_VALUE) begin
      if (state == 0 && mark === 32'h50575231) begin
        state = 1; t_start = cycle;
        fd = $fopen("start.txt", "w"); $fdisplay(fd, "START cycle=%0d", cycle); $fclose(fd);
        $display("MARKER START cycle=%0d", cycle);
        $stop;
      end else if (state == 1 && mark === 32'h50575232) begin
        state = 2;
        fd = $fopen("end.txt", "w"); $fdisplay(fd, "END cycle=%0d N=%0d", cycle, cycle - t_start); $fclose(fd);
        $display("MARKER END cycle=%0d N=%0d", cycle, cycle - t_start);
        $stop;
      end
    end
    if (cycle > 3000000) begin
      $display("TIMEOUT state=%0d", state);
      $finish;
    end
  end
endmodule
