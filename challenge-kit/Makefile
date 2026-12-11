# The kit has no dependencies. If python3 exists, these targets work.
PY ?= python3
DIR ?= ../challenge
export PYTHONPATH := $(CURDIR)

.PHONY: help demo eval test check trace record output report scaffold

help:
	@printf '%s\n' \
	  'make demo      run every case and show the decisions' \
	  'make eval      score the cases; non-zero on a failed gate' \
	  'make test      unit tests (stdlib unittest)' \
	  'make check     eval + test' \
	  'make trace     write out/trace.jsonl' \
	  'make record    call a live model once per case (needs AGENTKIT_MODEL)' \
	  'make output    write out/output.csv + out/output.jsonl' \
	  'make report    output + evaluation_report.md + usage_report.md' \
	  'make scaffold  copy the kit to $(DIR) and print the next steps'

demo: ; $(PY) -m agentkit demo
eval: ; $(PY) -m agentkit eval
test: ; $(PY) -m unittest discover -s tests -t . -v
check: eval test
trace: ; $(PY) -m agentkit trace
record: ; $(PY) -m agentkit record
output: ; $(PY) -m agentkit output
report: ; $(PY) -m agentkit report
scaffold: ; @sh scaffold.sh $(DIR)
