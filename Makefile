###  -*-Makefile-*-

# Copyright (c) 2018-2019 Bluespec, Inc. All Rights Reserved

# Piccolo RV32ACIMU with the window buffer: Verilator simulation build.
#
#   make                  build the simulator for the default configuration
#   make W=16 K=3 P=4     build another window-buffer configuration
#   make WIN_DRAIN_MODE=vector    build with the simulated vector consumer
#   make rtl              generate Verilog only
#   make clean            remove all build output
#
# W = image width, K = window size (KxK), P = rows per input strip.
# WIN_DRAIN_MODE = scalar (default): software reads windows with win.get.
#                  vector: a simulation model takes them and writes dump files.
# Each configuration and drain mode has its own folders under build/:
#   build/wb_W<W>_k<K>_p<P>/           generated sources, same for both modes
#   build/sim_W<W>_k<K>_p<P>_<mode>/   Verilog_RTL/, compiler output, exe_HW_sim

W ?= 16
K ?= 3
P ?= 8
WIN_DRAIN_MODE ?= scalar

ifeq ($(filter $(WIN_DRAIN_MODE),scalar vector),)
$(error WIN_DRAIN_MODE must be scalar or vector, not '$(WIN_DRAIN_MODE)')
endif

REPO    := $(CURDIR)
CONFIG   = W$(W)_k$(K)_p$(P)
WB_DIR   = $(REPO)/build/wb_$(CONFIG)
SIM_DIR  = $(REPO)/build/sim_$(CONFIG)_$(WIN_DRAIN_MODE)

TOPFILE   = $(REPO)/src_Testbench/Top/Top_HW_Side.bsv
TOPMODULE = mkTop_HW_Side
VTOP      = V$(TOPMODULE)_edited

SIM_EXE   = $(SIM_DIR)/exe_HW_sim
WB_STAMP  = $(WB_DIR)/generated.stamp
RTL_STAMP = $(SIM_DIR)/rtl.stamp

.PHONY: all
all: $(SIM_EXE)

.PHONY: rtl
rtl: $(RTL_STAMP)

.PHONY: clean
clean:
	rm -rf $(REPO)/build

.DELETE_ON_ERROR:

# ================================================================
# Window-buffer sources

WB_GEN       = $(REPO)/window_poc/gen_window_buffer.py
WB_TEMPLATES = $(wildcard $(REPO)/window_poc/templates/*.bsv)

$(WB_STAMP): $(WB_GEN) $(WB_TEMPLATES)
	python3 $(WB_GEN) $(W) $(K) $(P) --out $(WB_DIR)
	touch $@

# ================================================================
# Generate Verilog RTL from BSV sources (needs the Bluespec compiler, bsc)

CORE_DIRS = $(REPO)/src_Core/CPU:$(REPO)/src_Core/ISA:$(REPO)/src_Core/RegFiles:$(REPO)/src_Core/Core:$(REPO)/src_Core/Near_Mem_VM:$(REPO)/src_Core/PLIC:$(REPO)/src_Core/Near_Mem_IO:$(REPO)/src_Core/Debug_Module:$(REPO)/src_Core/BSV_Additional_Libs

TESTBENCH_DIRS = $(REPO)/src_Testbench/Top:$(REPO)/src_Testbench/SoC:$(REPO)/src_Testbench/Fabrics/AXI4

BSC_PATH = $(WB_DIR):$(REPO)/window_poc:$(CORE_DIRS):$(TESTBENCH_DIRS):+

BSC_FLAGS = \
	-D RV32 \
	-D ISA_PRIV_M  -D ISA_PRIV_U \
	-D ISA_I  -D ISA_M  -D ISA_A  -D ISA_C \
	-D SHIFT_BARREL \
	-D MULT_SYNTH \
	-D Near_Mem_Caches \
	-D FABRIC64 \
	-D ISA_WIN \
	-keep-fires -aggressive-conditions -no-warn-action-shadowing -no-show-timestamps -check-assert \
	-suppress-warnings G0020 \
	+RTS -K128M -RTS  -show-range-conflict \
	-cpp -Xcpp -I$(WB_DIR)

ifeq ($(WIN_DRAIN_MODE),vector)
BSC_FLAGS += -D WIN_DRAIN_VECTOR
endif

BSV_SOURCES = $(wildcard $(REPO)/window_poc/*.bsv \
			 $(REPO)/src_Core/*/*.bsv \
			 $(REPO)/src_Testbench/*/*.bsv \
			 $(REPO)/src_Testbench/*/*.bsvi \
			 $(REPO)/src_Testbench/Fabrics/*/*.bsv)

$(RTL_STAMP): $(WB_STAMP) $(BSV_SOURCES)
	@echo "INFO: Verilog RTL generation ..."
	mkdir -p $(SIM_DIR)/Verilog_RTL $(SIM_DIR)/build_dir
	cd $(SIM_DIR) && bsc -u -elab -verilog \
		-vdir Verilog_RTL  -bdir build_dir  -info-dir build_dir \
		$(BSC_FLAGS)  -p $(BSC_PATH)  $(TOPFILE)
	touch $@
	@echo "INFO: Verilog RTL is in $(SIM_DIR)/Verilog_RTL"

# ================================================================
# Compile and link the Verilog RTL into a Verilator executable

VERILATOR_FLAGS     = --stats --x-assign fast --x-initial fast --noassert --no-timing
VERILATOR_RESOURCES = $(REPO)/builds/Resources/Verilator_resources
C_IMPORTS           = $(REPO)/src_Testbench/Top/C_Imported_Functions.c

$(SIM_EXE): $(RTL_STAMP) $(C_IMPORTS) $(wildcard $(VERILATOR_RESOURCES)/*)
	@echo "INFO: Verilating Verilog files"
	rm -rf $(SIM_DIR)/obj_dir
	sed -f $(VERILATOR_RESOURCES)/sed_script.txt \
		$(SIM_DIR)/Verilog_RTL/$(TOPMODULE).v > $(SIM_DIR)/tmp1.v
	cat $(VERILATOR_RESOURCES)/verilator_config.vlt \
	    $(VERILATOR_RESOURCES)/import_DPI_C_decls.v \
	    $(SIM_DIR)/tmp1.v > $(SIM_DIR)/Verilog_RTL/$(TOPMODULE)_edited.v
	rm -f $(SIM_DIR)/tmp1.v
	cd $(SIM_DIR) && verilator \
		-IVerilog_RTL \
		-I$(REPO)/src_bsc_lib_RTL \
		$(VERILATOR_FLAGS) \
		--cc  $(TOPMODULE)_edited.v \
		--exe  sim_main.cpp \
		$(C_IMPORTS)
	@echo "INFO: Linking verilated files"
	cp -p $(VERILATOR_RESOURCES)/sim_main.cpp $(SIM_DIR)/obj_dir/sim_main.cpp
	cd $(SIM_DIR)/obj_dir; \
	   $(MAKE) -j -f $(VTOP).mk  $(VTOP) || true; \
	   if [ ! -x $(VTOP) ]; then \
	     echo "INFO: Verilator ALL.a fallback (xargs ARG_MAX)"; \
	     rm -f $(VTOP)__ALL.a; \
	     for f in $(VTOP)*.o; do ar -rc $(VTOP)__ALL.a $$f; done; \
	     ar -s $(VTOP)__ALL.a; \
	     c++ -Wl,-U,__Z15vl_time_stamp64v,-U,__Z13sc_time_stampv \
	       C_Imported_Functions.o sim_main.o verilated.o verilated_dpi.o verilated_threads.o \
	       $(VTOP)__ALL.a -pthread -lpthread -o $(VTOP); \
	   fi; \
	   cp -p $(VTOP) $@
	@echo "INFO: Created Verilator executable: $@"
