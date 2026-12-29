# Makefile for the cleaned window-buffer core.
#
# Usage:
#   make verilog K=3 P=8 IC=1024 D=8      Generate Verilog in generated/K_P/
#   make sim K=3 P=8 W=16 H=16            Build and run Bluesim testbench
#   make clean                             Remove build directory

BSC     = bsc
PYTHON  = python3.11
GEN     = gen/gen_core.py
TB_BSV  = tb/TbCore.bsv

K  ?= 3
P  ?= 8
IC ?= 1024
D  ?= 8
W  ?= 16
H  ?= 16
STALL_IN  ?= 0
STALL_OUT ?= 0
FIXED ?= 0

TAG     = $(K)_$(P)
GENDIR  = generated/$(TAG)
BUILDDIR = build/$(TAG)

BSC_FLAGS = +RTS -K2000M -RTS -steps-max-intervals 1600000 -no-warn-action-shadowing

FIXED_FLAG =
ifeq ($(FIXED),1)
FIXED_FLAG = --fixed
endif

.PHONY: verilog sim clean

verilog:
	@mkdir -p $(GENDIR)
	$(PYTHON) $(GEN) $(K) $(P) --ic $(IC) --d $(D) --out $(GENDIR) $(FIXED_FLAG)
	cd $(GENDIR) && $(BSC) -verilog -u -g mkHardware $(BSC_FLAGS) \
		-cpp -Xcpp "-I." Hardware.bsv 2>&1 | tee bsc_verilog_log.txt
	@# Update files.f with all .v files
	@cd $(GENDIR) && ls *.v > files.f
	@echo "Generated Verilog in $(GENDIR)/"

sim:
	@mkdir -p $(BUILDDIR)
	$(PYTHON) $(GEN) $(K) $(P) --ic $(IC) --d $(D) --out $(BUILDDIR) $(FIXED_FLAG)
	@echo "" >> $(BUILDDIR)/params.bsvh
	@echo "// Testbench configuration" >> $(BUILDDIR)/params.bsvh
	@echo "#define TB_WIDTH  $(W)" >> $(BUILDDIR)/params.bsvh
	@echo "#define TB_HEIGHT $(H)" >> $(BUILDDIR)/params.bsvh
	@echo "#define TB_K      $(K)" >> $(BUILDDIR)/params.bsvh
	@echo "#define TB_P      $(P)" >> $(BUILDDIR)/params.bsvh
	@echo "#define TB_STALL_IN  $(STALL_IN)" >> $(BUILDDIR)/params.bsvh
	@echo "#define TB_STALL_OUT $(STALL_OUT)" >> $(BUILDDIR)/params.bsvh
	$(BSC) -sim -u -g mkTbCore $(BSC_FLAGS) \
		-bdir $(BUILDDIR) -simdir $(BUILDDIR) \
		-p "$(BUILDDIR):%/Libraries" \
		-cpp -Xcpp "-I$(BUILDDIR)" $(TB_BSV)
	$(BSC) -sim -e mkTbCore -o $(BUILDDIR)/exe_sim \
		-bdir $(BUILDDIR) -simdir $(BUILDDIR) \
		-p "$(BUILDDIR):%/Libraries"
	cd $(BUILDDIR) && ./exe_sim

clean:
	rm -rf build/
