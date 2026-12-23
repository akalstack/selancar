.DEFAULT_GOAL := help
.PHONY: help core core-check core-test dev build test check lint format bench memory idle try-update release demo clean

help: ## Show this list
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | sed -E 's/^([a-z-]+):.*## (.*)/  make \1|\2/' | column -t -s '|'

core: ## Build the AI core when it changed. The other commands do this by themselves
	scripts/core.sh

core-check: ## Style, lint and all tests of the AI core
	scripts/core.sh --check

dev: ## Build from source and run (debug)
	scripts/dev.sh $(ARGS)

build: ## Build build/Selancar.app for Apple silicon and Intel (release)
	scripts/build.sh

test: ## Run the tests of the app. One part of them: make test ONLY=RoutineTests
	@scripts/test.sh $(ONLY)

core-test: ## Run the tests of the AI core. One part of them: make core-test ONLY=profiles
	@scripts/test.sh --core $(ONLY)

check: ## Compile and check that the layers stay apart
	scripts/check.sh

lint: ## Check the code style
	swift format lint --strict --recursive Sources Tests Tools Package.swift

format: ## Fix the code style
	swift format --in-place --recursive Sources Tests Tools Package.swift

bench: build ## Play every movement and measure the frame timing
	scripts/bench.sh full release --metronome

memory: ## Measure how much memory 100 sleeping tabs give back. Needs build/Selancar.app
	@sh scripts/memory.sh

idle: ## Measure what the app uses while nobody touches it, for six minutes. Needs build/Selancar.app
	@sh scripts/idle.sh 60 $(ARGS)

try-update: ## Update a test app from a server on this Mac, also with a wrong signature and a broken download
	scripts/try-update.sh

release: ## Practice a release: dmg and feed entry, without an account. See docs/releasing.md
	scripts/release.sh --dry-run

demo: ## Serve local test pages on http://127.0.0.1:8124
	python3 Tools/demo/server.py

clean: ## Remove everything that was built
	rm -rf .build build
