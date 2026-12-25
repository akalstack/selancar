#!/bin/sh
# Builds the AI core (core/) for Swift when it changed since the last time. Every make command runs this first.
#   scripts/core.sh              for Apple silicon and for every day: optimized, only not once more as a whole at the end
#   scripts/core.sh --silicon    for Apple silicon as it is published. "make build" and a release take it
#   scripts/core.sh --universal  for Intel too. Only "make build UNIVERSAL=1" needs that
#   scripts/core.sh --fast       not optimized, for work on the core itself
#   scripts/core.sh --resolve    only when there is no build at all: enough for tests that do not use the core
# or works on the core itself:
#   scripts/core.sh --check      style, lint and all its tests
#   scripts/core.sh --format     fixes the style
#   scripts/core.sh --lint       style and lint, and builds the tests without running them
#   scripts/core.sh --test-build only builds the tests
#   scripts/core.sh --test       runs its tests, all or those with a name
#   scripts/core.sh --version    of Rust
#
# Needs Rust from https://rustup.rs. Rust in another place is found with
#   git config selancar.rust <folder with rustup/ and cargo/>
# which then also keeps finished builds there, so several checkouts do not build the same core again.
set -eu
[ -n "${SELANCAR_GENTLE:-}" ] || exec "$(dirname "$0")/gently.sh" "$0" "$@"
cd "$(dirname "$0")/.."

rust="$(git config selancar.rust 2>/dev/null || true)"
if [ -n "$rust" ] && [ -d "$rust/cargo" ]; then
  export RUSTUP_HOME="$rust/rustup" CARGO_HOME="$rust/cargo" PATH="$rust/cargo/bin:$PATH"
else
  rust=
  export PATH="$PATH:$HOME/.cargo/bin"
fi
# Each checkout builds in its own folder. Cargo looks at the dates of files, not at the checkout they belong to, so with
# one folder for all it takes the core of another checkout for this one.
export CARGO_TARGET_DIR="$PWD/core/target"

# The same for tests and for the app. With another value, cargo would build everything again each time.
export MACOSX_DEPLOYMENT_TARGET=14.0
export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-4}"

lint() {
  cargo fmt --check
  cargo clippy --all-targets -- -D warnings
}
case "${1:-}" in
--check) cd core; lint; exec cargo test ;;
--lint) cd core; lint; exec cargo test --no-run ;;
--format) cd core; exec cargo fmt ;;
--test-build) cd core; exec cargo test --no-run ;;
--test) shift; cd core; exec cargo test --no-fail-fast "$@" ;;
--version) exec rustc --version ;;
esac

# SELANCAR_CORE=fast, silicon or universal does the same for every make command.
flavor="${SELANCAR_CORE:-quick}"
case "${1:-}" in
--fast) flavor=fast ;;
--silicon) flavor=silicon ;;
--universal) flavor=universal ;;
esac
made=core/SelancarAI/SelancarAIFFI.xcframework
swift=core/SelancarAI/Sources/SelancarAI/SelancarAI.swift
stamp=$made/built-from

# Fetches Sparkle once, after the core: the package cannot be read without it. By itself, SwiftPM would look for a GitHub
# login in the Keychain first, and wait for an answer.
finish() {
  ls -d .build/artifacts/*/Sparkle >/dev/null 2>&1 || swift package --disable-keychain resolve
  exit 0
}

if [ "${1:-}" = "--resolve" ] && [ -f "$swift" ] && [ -d "$made" ]; then finish; fi

# "own folder" leaves out what was kept while all checkouts built in one, and may hold the core of another.
source="$( (echo "own folder"; cat core/Cargo.toml core/Cargo.lock core/uniffi.toml core/scripts/build-apple.sh $(find core/src -type f | LC_ALL=C sort)) | shasum -a 256 | cut -c1-24)"
if [ -f "$swift" ] && [ -f "$stamp" ]; then
  case "$(cat "$stamp")" in
    "$source universal" | "$source $flavor") finish ;;
    # One that could be published is good enough for everything else.
    "$source silicon") [ "$flavor" = universal ] || finish ;;
  esac
fi

kept="$rust/built/$source-$flavor"
if [ -n "$rust" ] && [ -d "$kept" ]; then
  rm -rf "$made"
  cp -Rc "$kept/SelancarAIFFI.xcframework" "$made"
  cp "$kept/SelancarAI.swift" "$swift"
  # The copy keeps its old date. With that, Swift goes on with the header of the core before this one.
  find "$made" -type f -exec touch {} +
  finish
fi

command -v cargo >/dev/null || {
  echo "error: the AI core needs Rust. Install it from https://rustup.rs and run this again." >&2
  exit 1
}
echo "Building the AI core. This happens once, and again when core/ changes."
core/scripts/build-apple.sh "--$flavor"
echo "$source $flavor" >"$stamp"

if [ -n "$rust" ]; then
  mkdir -p "$rust/built"
  # Only the newest builds are worth their space.
  ls -dt "$rust/built"/*/ 2>/dev/null | tail -n +6 | while read -r old; do rm -rf "$old"; done
  rm -rf "$kept.new"; mkdir "$kept.new"
  cp -Rc "$made" "$swift" "$kept.new/"
  rm -rf "$kept"; mv "$kept.new" "$kept"
fi
finish
