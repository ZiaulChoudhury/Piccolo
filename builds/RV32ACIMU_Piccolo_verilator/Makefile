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

# Frozen LineBuffer snapshot: lb_4x4_k3_p4 (default) or lb_4x4_k3_p2
WINDOW_LB ?= lb_4x4_k3_p4
CUSTOM_DIRS = $(REPO)/window_poc/$(WINDOW_LB)
# INCLUDE_ACCEL0: optional MMIO harness (unused by win.* POC)
# ISA_WIN: Near_Mem-class WindowBuffer + custom-0 win.* instructions
BSC_COMPILATION_FLAGS += -D INCLUDE_ACCEL0 -D ISA_WIN -cpp -Xcpp -I$(REPO)/window_poc/$(WINDOW_LB)
ifdef LPACE
BSC_COMPILATION_FLAGS += -Xcpp -DLPACE=$(LPACE)
endif
