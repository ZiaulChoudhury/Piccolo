checking package dependencies
compiling ./linebuffer.bsv
code generation for mkLine starts
Warning: "linebuffer.bsv", line 40, column 8: (G0117)
  Rule `start' shadows the effects of `put' when they execute in the same
  clock cycle. Affected method calls:
    col.write, stored.write
  To silence this warning, use the `-no-warn-action-shadowing' flag.
Verilog file created: mkLine.v
compiling ./merger.bsv
code generation for mkMerge starts
Warning: "Prelude.bs", line 4084, column 0: (G0024)
  The function unfolding steps interval has been exceeded when unfolding
  `isRawUndefined'. The current number of steps is 100000. Next warning at
  200000 steps. Elaboration terminates at 160000000000 steps.
  During elaboration of the interface method `out_windows' at "merger.bsv",
  line 31, column 8.
  During elaboration of `mkMerge' at "merger.bsv", line 31, column 8.
Verilog file created: mkMerge.v
compiling ./Core.bsv
code generation for mkCore starts
Verilog file created: mkCore.v
compiling Hardware.bsv
code generation for mkHardware starts
Warning: "Prelude.bs", line 3747, column 0: (G0024)
  The function unfolding steps interval has been exceeded when unfolding
  `listPrimSomeBitsToList'. The current number of steps is 100000. Next
  warning at 200000 steps. Elaboration terminates at 160000000000 steps.
  During elaboration of the body of rule `rl_reduce' at "Hardware.bsv", line
  82, column 9.
  During elaboration of `mkHardware' at "Hardware.bsv", line 40, column 8.
Verilog file created: mkHardware.v
All packages are up to date.
