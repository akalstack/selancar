.DEFAULT_GOAL := help
.PHONY: help core core-check dev build test test-all check lint format bench typing memory idle try-update release demo clean

TESTS := python3 -B scripts/testing/run.py

help: ## Show this list
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | sed -E 's/^([a-z-]+):.*## (.*)/  make \1|\2/' | column -t -s '|'

core: ## Build the AI core when it changed. The other commands do this by themselves
	scripts/core.sh

core-check:
	@$(TESTS) --only core

dev: ## Build from source and run (debug)
	scripts/dev.sh $(ARGS)

build: ## Build build/Selancar.app for Apple silicon (release). For Intel too: make build UNIVERSAL=1
	scripts/build.sh $(if $(UNIVERSAL),--universal)

test: ## Test what your change touches. One part: make test ONLY=RoutineTests. Only look: make test PLAN=1
	@$(TESTS) $(if $(ONLY),--only "$(ONLY)") $(if $(PLAN),--plan)

test-all: ## Test everything, once when a part of the work is done. Knows when exactly this code has passed. Again anyway: FORCE=1
	@$(TESTS) --all $(if $(FORCE),--force) $(if $(PLAN),--plan)

check: ## Compile and check that the layers stay apart
	scripts/check.sh

lint: ## Check the code style
	scripts/gently.sh swift format lint --strict --recursive Sources Tests Tools Package.swift

format: ## Fix the code style
	swift format --in-place --recursive Sources Tests Tools Package.swift
	scripts/core.sh --format

bench: build ## Play every movement and measure the frame timing
	@$(TESTS) --screen scripts/bench.sh full release --metronome

typing: build ## Type in every input with much made-up data and measure each letter. More: ARGS=--busy
	@$(TESTS) --screen scripts/typing.sh typing --much $(ARGS)

memory: ## Measure how much memory 100 sleeping tabs give back. Needs build/Selancar.app
	@$(TESTS) --screen sh scripts/memory.sh

idle: ## Measure what the app uses while nobody touches it, for six minutes. Needs build/Selancar.app
	@$(TESTS) --screen sh scripts/idle.sh 60 $(ARGS)

try-update: ## Update a test app from a server on this Mac, also with a wrong signature and a broken download
	scripts/try-update.sh

release: ## Practice a release: dmg and feed entry, without an account. See docs/releasing.md
	scripts/release.sh --dry-run

demo: ## Serve local test pages on http://127.0.0.1:8124
	python3 Tools/demo/server.py

clean: ## Remove everything that was built
	rm -rf .build build
