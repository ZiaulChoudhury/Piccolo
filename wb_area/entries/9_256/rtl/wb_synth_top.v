// K=9 P=256 W=2048. Written by wb_area/gen_top.py. Do not edit.

// The window buffer: mkLine and mkMerge joined as rl_line_to_merge joins them in
// src_Core/CPU/WindowBuffer.bsv. Its utilization row is the reported result.
(* keep_hierarchy = "yes" *)
module wb_core (
  input               CLK,
  input               RST_N,
  input               clean,
  input               configure,
  input               in_valid,
  output              in_ready,
  input  [2047:0] in_data,
  output              out_valid,
  input               out_ready,
  output [165887:0] out_data
);
  wire line_ready, merge_ready;
  wire move = line_ready && merge_ready;
  wire [2111:0] vector;

  (* keep_hierarchy = "yes" *)
  mkLine px (
    .CLK(CLK), .RST_N(RST_N),
    .put_datas(in_data), .EN_put(in_valid && in_ready), .RDY_put(in_ready),
    .EN_get(move), .get(vector), .RDY_get(line_ready),
    .EN_clean_line(clean), .RDY_clean_line(),
    .configure_ix(16'd2048), .configure_tx(2'd0), .configure__s1(10'd0),
    .configure__s2(10'd248), .configure__s3(10'd256), .configure__s4(10'd8),
    .EN_configure(configure), .RDY_configure(),
    .put_ready(), .RDY_put_ready(), .get_ready(), .RDY_get_ready(),
    .has_input(), .RDY_has_input(), .drained(), .RDY_drained());

  (* keep_hierarchy = "yes" *)
  mkMerge mx (
    .CLK(CLK), .RST_N(RST_N),
    .put_datas(vector), .EN_put(move), .RDY_put(merge_ready),
    .EN_get_beat(out_valid && out_ready), .get_beat(out_data), .RDY_get_beat(out_valid),
    .configure_a(6'd9), .configure_i(4'd8), .configure_m({9{1'b1}}),
    .configure_bx(4'd0), .configure_br(10'd0), .configure_wx(16'd2048),
    .EN_configure(configure), .RDY_configure(),
    .EN_clear_state(clean), .RDY_clear_state(),
    .drained(), .RDY_drained());
endmodule

// XOR of all inputs, 36 per registered stage.
module xor_tree #(parameter N = 1) (input CLK, input [N-1:0] d, output q);
  localparam G = (N + 35) / 36;
  wire [36*G-1:0] padded = d;
  reg  [G-1:0] s;
  integer i;
  always @(posedge CLK)
    for (i = 0; i < G; i = i + 1) s[i] <= ^padded[36*i +: 36];
  generate
    if (G == 1) begin : last
      assign q = s[0];
    end
    else begin : more
      xor_tree #(G) next (CLK, s, q);
    end
  endgenerate
endmodule

module wb_synth_top (
  input        CLK,
  input        RST_N,
  output [3:0] sig,
  output       sig_valid
);
  // Clear, configure, then stream without a pause.
  reg [1:0] step;
  always @(posedge CLK)
    if (!RST_N) step <= 2'd0;
    else if (step != 2'd2) step <= step + 2'd1;

  // Hybrid cellular automaton. Every input bit is its own cell, so no two are
  // equal or inverted copies. The 32 cells at each end are not used.
  localparam [2111:0] RULE = 2112'h283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283b8941dc4a0ee250771283;
  localparam [2111:0] SEED = 2112'h55453492ca2aaaaaaaaaaa29a496515555555555514d24b28aaaaaaaaaaa8a69259455555555555453492ca2aaaaaaaaaaa29a496515555555555514d24b28aaaaaaaaaaa8a69259455555555555453492ca2aaaaaaaaaaa29a496515555555555514d24b28aaaaaaaaaaa8a69259455555555555453492ca2aaaaaaaaaaa29a496515555555555514d24b28aaaaaaaaaaa8a69259455555555555453492ca2aaaaaaaaaaa29a496515555555555514d24b28aaaaaaaaaaa8a69259455555555555453492ca2aaaaaaaaaaa29a496515555555555514d24b28aaaaaaaaaaa8a69259455555555555453492ca2aaaaaaaaaaa29a496515555555555514d24b28aaaaaaaaaaa8a6925;
  reg [2111:0] src;
  always @(posedge CLK)
    if (!RST_N) src <= SEED;
    else src <= {src[2110:0], 1'b0} ^ {1'b0, src[2111:1]} ^ (src & RULE);

  wire beat_valid;
  wire [165887:0] beat;
  wb_core core (
    .CLK(CLK), .RST_N(RST_N), .clean(step == 2'd0), .configure(step == 2'd1),
    .in_valid(step == 2'd2), .in_ready(), .in_data(src[32 +: 2048]),
    .out_valid(beat_valid), .out_ready(1'b1), .out_data(beat));

  // One parity per lane. Each lane feeds one signature bit, chosen so that the
  // copies of a pixel in neighbouring lanes never cancel in all of them.
  wire [255:0] lane;
  genvar g;
  generate
    for (g = 0; g < 256; g = g + 1) begin : lanes
      xor_tree #(648) parity (CLK, beat[648*g +: 648], lane[g]);
    end
  endgenerate
  xor_tree #(256) sig0 (CLK, lane & 256'h9191919191919191919191919191919191919191919191919191919191919191, sig[0]);
  xor_tree #(256) sig1 (CLK, lane & 256'h2222222222222222222222222222222222222222222222222222222222222222, sig[1]);
  xor_tree #(256) sig2 (CLK, lane & 256'h4444444444444444444444444444444444444444444444444444444444444444, sig[2]);
  xor_tree #(256) sig3 (CLK, lane & 256'h808080808080808080808080808080808080808080808080808080808080808, sig[3]);

  reg [3:0] valid_pipe;
  always @(posedge CLK)
    if (!RST_N) valid_pipe <= 0;
    else valid_pipe <= {valid_pipe, beat_valid};
  assign sig_valid = valid_pipe[3];
endmodule
