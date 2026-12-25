#!/bin/sh
# Builds the core for Swift: core/SelancarAI/SelancarAIFFI.xcframework and its Swift file.
#
#   scripts/build-apple.sh --silicon    for Apple silicon, as it is published
#   scripts/build-apple.sh --quick      the same without optimizing it once more as a whole, for every day
#   scripts/build-apple.sh --universal  for Intel too
#   scripts/build-apple.sh --fast       only for this Mac and not optimized, for trying things out
set -eu
cd "$(dirname "$0")/.."

export MACOSX_DEPLOYMENT_TARGET=14.0
export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-2}"
target="${CARGO_TARGET_DIR:-target}"
out="$target/apple"
rm -rf "$out"
mkdir -p "$out/headers" "$out/swift"

if [ "${1:-}" = "--fast" ]; then
	cargo build --lib --bin selancar-mcp
	cp "$target/debug/libselancar_ai.a" "$out/libselancar_ai.a"
	cp "$target/debug/selancar-mcp" "$out/selancar-mcp"
else
	archs=aarch64
	profile=release
	[ "${1:-}" = "--quick" ] && profile=quick
	[ "${1:-}" = "--universal" ] && archs="aarch64 x86_64"
	set --
	for arch in $archs; do
		cargo build --lib --bin selancar-mcp --profile "$profile" --target "$arch-apple-darwin"
		set -- "$@" "$target/$arch-apple-darwin/$profile/libselancar_ai.a"
	done
	lipo -create -output "$out/libselancar_ai.a" "$@"
	set --
	for arch in $archs; do set -- "$@" "$target/$arch-apple-darwin/$profile/selancar-mcp"; done
	lipo -create -output "$out/selancar-mcp" "$@"
fi

bindgen() { cargo run --quiet --features bindgen --bin uniffi-bindgen -- "$@"; }
bindgen --swift-sources "$out/libselancar_ai.a" "$out/swift"
bindgen --headers "$out/libselancar_ai.a" "$out/headers"
bindgen --modulemap --module-name SelancarAIFFI --modulemap-filename module.modulemap "$out/libselancar_ai.a" "$out/headers"

rm -rf SelancarAI/SelancarAIFFI.xcframework
xcodebuild -create-xcframework -library "$out/libselancar_ai.a" -headers "$out/headers" \
	-output SelancarAI/SelancarAIFFI.xcframework >/dev/null
# The program that other AI apps start. scripts/build.sh puts it into the app.
strip -x "$out/selancar-mcp"
cp "$out/selancar-mcp" SelancarAI/SelancarAIFFI.xcframework/selancar-mcp
cp "$out/swift/SelancarAI.swift" SelancarAI/Sources/SelancarAI/SelancarAI.swift
echo "Built SelancarAI/SelancarAIFFI.xcframework for: $(lipo -archs "$out/libselancar_ai.a")"
