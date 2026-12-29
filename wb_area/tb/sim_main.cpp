// Clock and reset for mkTbLineMerge. A few reset cycles, then run to $finish.
#include "VmkTbLineMerge.h"
#include "verilated.h"

int main(int argc, char **argv) {
  VerilatedContext ctx;
  ctx.commandArgs(argc, argv);
  VmkTbLineMerge top{&ctx};
  top.RST_N = 0;
  for (int cycle = 0; !ctx.gotFinish(); cycle++) {
    top.CLK = 1;
    top.eval();
    top.CLK = 0;
    top.RST_N = cycle >= 5;   // not at the rising edge, where registers sample it
    top.eval();
  }
  top.final();
  return 0;
}
