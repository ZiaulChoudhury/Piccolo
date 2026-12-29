# Makefile for the cleaned window-buffer core.
#
# Usage:
#   make verilog K=3 P=8 IC=1024 D=8      Generate Verilog in generated/3_8/
#   make sim K=3 P=8 W=16 H=16            Build and run Bluesim testbench
#   make clean                             Remove build directory

BSC     = bsc
PYTHON  = python3.11
GEN     = gen/gen_core.py
TB_BSV  = tb/TbCore.bsv

# Defaults
K  ?= 3
P  ?= 8
IC ?= 1024
D  ?= 8
W  ?= 16
H  ?= 16

# Derived
TAG     = $(K)_$(P)
GENDIR  = generated/$(TAG)
BUILDDIR = build/$(TAG)

BSC_FLAGS = +RTS -K2000M -RTS -steps-max-intervals 1600000 -no-warn-action-shadowing
BSC_CPP   = -cpp -Xcpp "-I$(GENDIR)"

.PHONY: verilog sim clean

# ---- Generate BSV and compile to Verilog ----
verilog:
	@mkdir -p $(GENDIR)
	$(PYTHON) $(GEN) $(K) $(P) --ic $(IC) --d $(D) --out $(GENDIR)
	cd $(GENDIR) && $(BSC) -verilog -u -g mkHardware $(BSC_FLAGS) \
		-no-warn-action-shadowing -cpp -Xcpp "-I." Hardware.bsv 2>&1 | tee bsc_verilog_log.txt
	@# Collect all needed Verilog into files.f
	@cd $(GENDIR) && ls *.v > files.f
	@# Add Bluespec library modules
	@echo "# Bluespec library modules" >> $(GENDIR)/files.f
	@# Write constraints
	@echo 'create_clock -period 5.000 -name CLK [get_ports CLK]' > $(GENDIR)/constraints.xdc
	@# Write manifest
	@echo "K_MAX=$(K) P_MAX=$(P) IC_MAX=$(IC) D=$(D)" > $(GENDIR)/manifest.txt
	@echo "top=mkHardware" >> $(GENDIR)/manifest.txt
	@echo "Generated Verilog in $(GENDIR)/"

# ---- Build and run Bluesim testbench ----
sim:
	@mkdir -p $(BUILDDIR)
	$(PYTHON) $(GEN) $(K) $(P) --ic $(IC) --d $(D) --out $(BUILDDIR)
	@# Append TB config macros
	@echo "" >> $(BUILDDIR)/params.bsvh
	@echo "// Testbench configuration" >> $(BUILDDIR)/params.bsvh
	@echo "#define TB_WIDTH  $(W)" >> $(BUILDDIR)/params.bsvh
	@echo "#define TB_HEIGHT $(H)" >> $(BUILDDIR)/params.bsvh
	@echo "#define TB_K      $(K)" >> $(BUILDDIR)/params.bsvh
	@echo "#define TB_P      $(P)" >> $(BUILDDIR)/params.bsvh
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
