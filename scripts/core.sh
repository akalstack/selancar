#!/bin/sh
# Builds the AI core (core/) for Swift when it changed since the last time. Every make command runs this first.
#   scripts/core.sh           for Apple silicon and Intel
#   scripts/core.sh --fast    only this Mac and not optimized, for work on the core itself
#   scripts/core.sh --check   style, lint and tests of the core instead
#   scripts/core.sh --test    only its tests, all or those with a name
#
# Needs Rust from https://rustup.rs. Rust in another place is found with
#   git config selancar.rust <folder with rustup/ and cargo/>
# which then also keeps finished builds there, so several checkouts do not build the same core again.
set -eu
cd "$(dirname "$0")/.."

rust="$(git config selancar.rust 2>/dev/null || true)"
if [ -n "$rust" ] && [ -d "$rust/cargo" ]; then
  export RUSTUP_HOME="$rust/rustup" CARGO_HOME="$rust/cargo" PATH="$rust/cargo/bin:$PATH"
  export CARGO_TARGET_DIR="$rust/target"
else
  rust=
  export PATH="$PATH:$HOME/.cargo/bin"
fi

if [ "${1:-}" = "--check" ]; then exec core/scripts/check.sh; fi
if [ "${1:-}" = "--test" ]; then
  shift
  cd core
  exec cargo test "$@"
fi

# SELANCAR_CORE=fast does the same as --fast for every make command.
flavor="${SELANCAR_CORE:-universal}"; [ "${1:-}" = "--fast" ] && flavor=fast
made=core/SelancarAI/SelancarAIFFI.xcframework
swift=core/SelancarAI/Sources/SelancarAI/SelancarAI.swift
stamp=$made/built-from

# Fetches Sparkle once, after the core: the package cannot be read without it. By itself, SwiftPM would look for a GitHub
# login in the Keychain first, and wait for an answer.
finish() {
  ls -d .build/artifacts/*/Sparkle >/dev/null 2>&1 || swift package --disable-keychain resolve
  exit 0
}

source="$(cat core/Cargo.toml core/Cargo.lock core/uniffi.toml core/scripts/build-apple.sh $(find core/src -type f | LC_ALL=C sort) | shasum -a 256 | cut -c1-24)"
if [ -f "$swift" ] && [ -f "$stamp" ]; then
  case "$(cat "$stamp")" in
    "$source universal" | "$source $flavor") finish ;;
  esac
fi

kept="$rust/built/$source-$flavor"
if [ -n "$rust" ] && [ -d "$kept" ]; then
  rm -rf "$made"
  cp -Rc "$kept/SelancarAIFFI.xcframework" "$made"
  cp "$kept/SelancarAI.swift" "$swift"
  finish
fi

command -v cargo >/dev/null || {
  echo "error: the AI core needs Rust. Install it from https://rustup.rs and run this again." >&2
  exit 1
}
echo "Building the AI core. This happens once, and again when core/ changes."
if [ "$flavor" = fast ]; then core/scripts/build-apple.sh --fast; else core/scripts/build-apple.sh; fi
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
