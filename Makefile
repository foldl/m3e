.PHONY: test test-unit test-smoke test-regression lint clean

test: test-unit test-smoke test-regression

test-unit:
	bash scripts/run_unit_tests.sh

test-smoke:
	bash scripts/run_tests.sh

test-regression:
	bash scripts/run_regression.sh

lint:
	bash scripts/lint_rtl.sh

clean:
	rm -rf sim/out

