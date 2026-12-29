# Window-buffer core. See README.md.
#
#   make verilog K=3 P=8 IC=1024 D=8 [FIXED=1]   self-contained Verilog folder
#   make all-verilog [JOBS=4]                    the 18 required configurations
#   make fixed-verilog [JOBS=4]                  fixed-mode sweep, 36 configurations
#   make test                                    functional tests (Bluesim)
#   make smoke                                   mkHardware in xsim (needs Vivado)

PYTHON ?= python3.11
BSC    ?= bsc
K      ?= 3
P      ?= 8
IC     ?= 1024
D      ?= 8
FIXED  ?= 0
JOBS   ?= 4

FIXED_FLAG := $(if $(filter 1,$(FIXED)),--fixed)
OUT        ?= generated/$(K)_$(P)$(if $(filter 1,$(FIXED)),_fixed)

CONFIGS := $(foreach k,3 5 7 9,$(foreach p,1 2 8 64,$(k)_$(p))) 3_512 9_512
BSC_FLAGS := -verilog -u -g mkHardware +RTS -K2000M -RTS \
             -steps-max-intervals 1600000 -cpp -Xcpp -I.

FIXED_CONFIGS := $(foreach p,2 4 8 16 32 64 128 256 512,$(foreach k,3 5 7 9,$(k)_$(p)))

.PHONY: verilog all-verilog fixed-verilog test smoke clean

verilog:
	rm -rf $(OUT)
	$(PYTHON) gen/gen_core.py $(K) $(P) --ic $(IC) --d $(D) $(FIXED_FLAG) --out $(OUT)
	cd $(OUT) && $(BSC) $(BSC_FLAGS) Hardware.bsv > bsc_log.md 2>&1 || { cat bsc_log.md; exit 1; }
	$(PYTHON) gen/finish_verilog.py $(OUT) $(K) $(P) $(IC) $(D) $(FIXED_FLAG)

# Named explicitly: some terminals override argv[0], which breaks $(MAKE).
MAKE := make

all-verilog:
	@$(MAKE) --no-print-directory -k -j$(JOBS) $(addprefix v-,$(CONFIGS))
	@echo "$(words $(CONFIGS)) configurations built"

fixed-verilog:
	@$(MAKE) --no-print-directory -k -j$(JOBS) $(addprefix f-,$(FIXED_CONFIGS))
	@echo "$(words $(FIXED_CONFIGS)) fixed-mode configurations built"

# Build one configuration. Reports the result, keeps the log, and on failure removes
# the manifest so that the folder cannot be synthesized by mistake.
# $(1) output folder, $(2) FIXED, $(3) log directory
define build_one
@mkdir -p $(3); s=$$(date +%s); \
if $(MAKE) --no-print-directory verilog K=$(word 1,$(subst _, ,$*)) P=$(word 2,$(subst _, ,$*)) \
     FIXED=$(2) OUT=$(1)/$* > $(3)/$*.log 2>&1; \
then echo "$$(grep '^PASS' $(3)/$*.log), $$(($$(date +%s)-s)) s" | tee $(3)/$*.result; \
else rm -f $(1)/$*/manifest.txt; \
     { echo "FAIL $*, $$(($$(date +%s)-s)) s, log $(3)/$*.log"; tail -n 4 $(3)/$*.log; } | tee $(3)/$*.result; \
     exit 1; fi
endef

v-%:
	$(call build_one,generated,0,build/log_configurable)

f-%:
	$(call build_one,generated_fixed,1,build/log_fixed)

test:
	$(PYTHON) gen/check_source.py
	$(PYTHON) tb/run_tests.py

smoke:
	$(PYTHON) tb/smoke_hw.py

clean:
	rm -rf build
