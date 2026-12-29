# make -C wb_area entry K=5 P=16   one entry: generate, validate, wrap, synthesize
# make -C wb_area all              all 16, small to large P; finished ones are kept
# make -C wb_area soc              only the validation of (3,4) inside Piccolo
# make -C wb_area verify           is the synthesized RTL the RTL of these sources?
# make -C wb_area faults           plant faults; the standalone test must catch them
# make -C wb_area results          rebuild results.csv and the table in REPORT.md
#
# Needs bsc, verilator, vivado and xsim in PATH. See README.md.
PYTHON ?= python3
export PYTHON
export PYTHONDONTWRITEBYTECODE = 1

ENTRIES = 3_4 5_4 7_4 9_4 3_16 5_16 7_16 9_16 3_64 5_64 7_64 9_64 3_256 5_256 7_256 9_256

.PHONY: entry all soc results verify faults

entry:
	@test -n "$(K)" -a -n "$(P)" || { echo "usage: make entry K=5 P=16"; exit 2; }
	$(if $(filter 3_4,$(K)_$(P)),./soc_validate.sh)
	$(PYTHON) flow.py $(K) $(P); rc=$$?; $(PYTHON) results.py || rc=1; exit $$rc

# A failed entry does not stop the others. Its row says why.
all:
	@bad=0; for e in $(ENTRIES); do \
	   $(PYTHON) flow.py $${e%_*} $${e#*_} --done && continue; \
	   $(MAKE) --no-print-directory entry K=$${e%_*} P=$${e#*_} || bad=1; \
	done; exit $$bad

soc:
	./soc_validate.sh

results:
	$(PYTHON) results.py

verify:
	$(PYTHON) verify.py

faults:
	$(PYTHON) tb/planted_faults.py
