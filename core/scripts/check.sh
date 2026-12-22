#!/bin/sh
# Style, lint and all tests of the core. Needs no plan and no network.
set -eu
cd "$(dirname "$0")/.."
export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-2}"
cargo fmt --check
cargo clippy --all-targets -- -D warnings
cargo test
