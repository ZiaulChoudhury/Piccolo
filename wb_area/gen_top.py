#!/usr/bin/env python3
"""Generate the synthesis wrapper of one entry.

    python3 wb_area/gen_top.py K P --width W --out DIR

DIR/rtl/wb_synth_top.v   wb_core (mkLine + mkMerge) with a stimulus source and an
                         output reduction around it. Same four signature pins,
                         valid, clock and reset for every entry.
DIR/files.f              sources, relative to DIR
DIR/constraints.xdc      200 MHz clock
"""
import argparse
import sys
from pathlib import Path

SIG = 4         # signature pins
GUARD = 32      # unused automaton cells at each end of the source
FAN = 36        # inputs of one registered XOR stage

XDC = "create_clock -period 5.000 -name CLK [get_ports CLK]\n"


def lane_bit(i):
    """Signature bit that lane i feeds."""
    return (0, 1, 2, 3, 0, 1, 2, 0)[i % 8]


def depth(n):
    """Registered stages of an xor_tree with n inputs."""
    d = 1
    while n > FAN:
        n, d = -(-n // FAN), d + 1
    return d


def check_no_cancel(k, p):
    """A pixel appears in up to K neighbouring lanes. In at least one signature
    bit it must appear an odd number of times, or its copies cancel."""
    for row in range(p + k - 1):
        lanes = [j for j in range(p) if j <= row < j + k]
        if not any(sum(lane_bit(j) == b for j in lanes) % 2 for b in range(SIG)):
            sys.exit(f"row {row} of a beat cancels in every signature bit")


def const(bits):
    """Verilog literal; bits[0] is the least significant."""
    return f"{len(bits)}'h{sum(b << i for i, b in enumerate(bits)):x}"


def top(k, p, w):
    pb, wb = p * 8, k * k * 8
    cells = pb + 2 * GUARD
    rule = const([(i * i + i // 3) % 7 < 3 for i in range(cells)])
    seed = const([(i * 5 + (i // 7) * 3 + 1) % 11 < 5 for i in range(cells)])
    masks = "\n".join(
        f"  xor_tree #({p}) sig{b} (CLK, lane & {const([lane_bit(i) == b for i in range(p)])}, sig[{b}]);"
        for b in range(SIG))
    # The values src_Core/CPU/WindowBuffer.bsv passes.
    pad = p + k - 1
    s = (1, 1, pad - k + 1, pad - k + 1) if p < k else (0, 0, p - k + 1, pad - k + 1)
    return f"""// K={k} P={p} W={w}. Written by wb_area/gen_top.py. Do not edit.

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
  input  [{pb - 1}:0] in_data,
  output              out_valid,
  input               out_ready,
  output [{wb * p - 1}:0] out_data
);
  wire line_ready, merge_ready;
  wire move = line_ready && merge_ready;
  wire [{pad * 8 - 1}:0] vector;

  (* keep_hierarchy = "yes" *)
  mkLine px (
    .CLK(CLK), .RST_N(RST_N),
    .put_datas(in_data), .EN_put(in_valid && in_ready), .RDY_put(in_ready),
    .EN_get(move), .get(vector), .RDY_get(line_ready),
    .EN_clean_line(clean), .RDY_clean_line(),
    .configure_ix(16'd{w}), .configure_tx(2'd{s[0]}), .configure__s1(10'd{s[1]}),
    .configure__s2(10'd{s[2]}), .configure__s3(10'd{s[3]}), .configure__s4(10'd{k - 1}),
    .EN_configure(configure), .RDY_configure(),
    .put_ready(), .RDY_put_ready(), .get_ready(), .RDY_get_ready(),
    .has_input(), .RDY_has_input(), .drained(), .RDY_drained());

  (* keep_hierarchy = "yes" *)
  mkMerge mx (
    .CLK(CLK), .RST_N(RST_N),
    .put_datas(vector), .EN_put(move), .RDY_put(merge_ready),
    .EN_get_beat(out_valid && out_ready), .get_beat(out_data), .RDY_get_beat(out_valid),
    .configure_a(6'd{k}), .configure_i(4'd{k - 1}), .configure_m({{{k}{{1'b1}}}}),
    .configure_bx(4'd0), .configure_br(10'd0), .configure_wx(16'd{w}),
    .EN_configure(configure), .RDY_configure(),
    .EN_clear_state(clean), .RDY_clear_state(),
    .drained(), .RDY_drained());
endmodule

// XOR of all inputs, {FAN} per registered stage.
module xor_tree #(parameter N = 1) (input CLK, input [N-1:0] d, output q);
  localparam G = (N + {FAN - 1}) / {FAN};
  wire [{FAN}*G-1:0] padded = d;
  reg  [G-1:0] s;
  integer i;
  always @(posedge CLK)
    for (i = 0; i < G; i = i + 1) s[i] <= ^padded[{FAN}*i +: {FAN}];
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
  output [{SIG - 1}:0] sig,
  output       sig_valid
);
  // Clear, configure, then stream without a pause.
  reg [1:0] step;
  always @(posedge CLK)
    if (!RST_N) step <= 2'd0;
    else if (step != 2'd2) step <= step + 2'd1;

  // Hybrid cellular automaton. Every input bit is its own cell, so no two are
  // equal or inverted copies. The {GUARD} cells at each end are not used.
  localparam [{cells - 1}:0] RULE = {rule};
  localparam [{cells - 1}:0] SEED = {seed};
  reg [{cells - 1}:0] src;
  always @(posedge CLK)
    if (!RST_N) src <= SEED;
    else src <= {{src[{cells - 2}:0], 1'b0}} ^ {{1'b0, src[{cells - 1}:1]}} ^ (src & RULE);

  wire beat_valid;
  wire [{wb * p - 1}:0] beat;
  wb_core core (
    .CLK(CLK), .RST_N(RST_N), .clean(step == 2'd0), .configure(step == 2'd1),
    .in_valid(step == 2'd2), .in_ready(), .in_data(src[{GUARD} +: {pb}]),
    .out_valid(beat_valid), .out_ready(1'b1), .out_data(beat));

  // One parity per lane. Each lane feeds one signature bit, chosen so that the
  // copies of a pixel in neighbouring lanes never cancel in all of them.
  wire [{p - 1}:0] lane;
  genvar g;
  generate
    for (g = 0; g < {p}; g = g + 1) begin : lanes
      xor_tree #({wb}) parity (CLK, beat[{wb}*g +: {wb}], lane[g]);
    end
  endgenerate
{masks}

  reg [{depth(wb) + depth(p) - 1}:0] valid_pipe;
  always @(posedge CLK)
    if (!RST_N) valid_pipe <= 0;
    else valid_pipe <= {{valid_pipe, beat_valid}};
  assign sig_valid = valid_pipe[{depth(wb) + depth(p) - 1}];
endmodule
"""


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("K", type=int)
    ap.add_argument("P", type=int)
    ap.add_argument("--width", type=int, default=2048)
    ap.add_argument("--out", type=Path, required=True)
    a = ap.parse_args()
    check_no_cancel(a.K, a.P)
    (a.out / "rtl").mkdir(parents=True, exist_ok=True)
    (a.out / "rtl" / "wb_synth_top.v").write_text(top(a.K, a.P, a.width))
    (a.out / "files.f").write_text(
        "rtl/BRAM2.v\nrtl/mkLine.v\nrtl/mkMerge.v\nrtl/wb_synth_top.v\n")
    (a.out / "constraints.xdc").write_text(XDC)


if __name__ == "__main__":
    main()
