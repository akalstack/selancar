#!/bin/sh
# Quick check: compiles the app for this Mac and keeps the layers apart.
set -eu
cd "$(dirname "$0")/.."

fail() { echo "error: $1" >&2; exit 1; }
if grep -rln "import WebKit" Sources | grep -v "^Sources/SelancarWebKit/"; then
  fail "Only SelancarWebKit may import WebKit."
fi
if grep -rlE "import (AppKit|SwiftUI|WebKit)" Sources/SelancarCore; then
  fail "SelancarCore must stay free of interface frameworks."
fi
scripts/core.sh
swift build --disable-keychain
