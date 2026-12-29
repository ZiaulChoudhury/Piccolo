# Window-buffer core. See README.md.
#
#   make verilog K=3 P=8 IC=1024 D=8 [FIXED=1]   self-contained Verilog folder
#   make all-verilog [JOBS=4]                    the 18 required configurations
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

.PHONY: verilog all-verilog test smoke clean

verilog:
	rm -rf $(OUT)
	$(PYTHON) gen/gen_core.py $(K) $(P) --ic $(IC) --d $(D) $(FIXED_FLAG) --out $(OUT)
	cd $(OUT) && $(BSC) $(BSC_FLAGS) Hardware.bsv > bsc_log.md 2>&1 || { cat bsc_log.md; exit 1; }
	$(PYTHON) gen/finish_verilog.py $(OUT) $(K) $(P) $(IC) $(D) $(FIXED_FLAG)

# Named explicitly: some terminals override argv[0], which breaks $(MAKE).
MAKE := make

all-verilog:
	$(MAKE) -j$(JOBS) $(addprefix v-,$(CONFIGS))
	@for c in $(CONFIGS); do test -f generated/$$c/manifest.txt || { echo "missing $$c"; exit 1; }; done
	@echo "$(words $(CONFIGS)) configurations built"

v-%:
	@s=$$(date +%s); $(MAKE) --no-print-directory verilog K=$(word 1,$(subst _, ,$*)) \
	  P=$(word 2,$(subst _, ,$*)) | tail -n 1 | { read -r l; echo "$$l, $$(($$(date +%s)-s)) s"; }

test:
	$(PYTHON) gen/check_source.py
	$(PYTHON) tb/run_tests.py

smoke:
	$(PYTHON) tb/smoke_hw.py

clean:
	rm -rf build
