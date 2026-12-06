PYTHON ?= python3

.PHONY: check lint test

check: lint test

lint:
	pre-commit run --all-files --show-diff-on-failure

test:
	$(PYTHON) tests/test_machine_report.py
