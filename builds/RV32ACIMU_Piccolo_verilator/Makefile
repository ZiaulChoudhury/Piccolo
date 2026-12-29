###  -*-Makefile-*-

# *** DO NOT EDIT! ***
# *** This file is program-generated, not hand-written. ***
# ================================================================

REPO ?= ../..
ARCH ?= RV32ACIMU

# ================================================================
# RISC-V config macros passed into Bluespec 'bsc' compiler

BSC_COMPILATION_FLAGS += \
	-D RV32 \
	-D ISA_PRIV_M  -D ISA_PRIV_U  \
	-D ISA_I  -D ISA_M  -D ISA_A  -D ISA_C  \
	-D SHIFT_BARREL    \
	-D MULT_SYNTH    \
	-D Near_Mem_Caches    \
	-D FABRIC64    \


# Default ISA test

TEST ?= rv32ui-p-add

#================================================================
# Common boilerplate rules

include $(REPO)/builds/Resources/Include_Common.mk

#================================================================
# Makefile rules for building for specific simulator: verilator

include $(REPO)/builds/Resources/Include_verilator.mk

# Window-buffer sources, generated for the chosen configuration
W ?= 16
K ?= 3
P ?= 8
WB_DIR = $(REPO)/build/wb_W$(W)_k$(K)_p$(P)

.PHONY: window_buffer
window_buffer:
	python3 $(REPO)/window_poc/gen_window_buffer.py $(W) $(K) $(P) --out $(WB_DIR)

compile: window_buffer

CUSTOM_DIRS = $(WB_DIR):$(REPO)/window_poc
BSC_COMPILATION_FLAGS += -D ISA_WIN -cpp -Xcpp -I$(WB_DIR)
WIN_DRAIN_MODE ?= scalar
ifeq ($(WIN_DRAIN_MODE),vector)
BSC_COMPILATION_FLAGS += -D WIN_DRAIN_VECTOR
endif
