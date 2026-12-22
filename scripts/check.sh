#!/bin/sh
# Quick check: compiles the app for this Mac and keeps the layers apart.
set -eu
cd "$(dirname "$0")/.."

fail() { echo "error: $1" >&2; exit 1; }
if grep -rln "import WebKit" Sources | grep -v "^Sources/SelancarWebKit/"; then
  fail "Only SelancarWebKit may import WebKit."
fi
if grep -rln "import CSelancarBridge" Sources | grep -v "^Sources/SelancarChromium/"; then
  fail "Only SelancarChromium may talk to Chromium."
fi
if grep -rniE "nsview|nswindow|cocoa|appkit" chromium/selancar --include='*.h' --include='*.cc' | grep -vE "native\.h|//"; then
  fail "Mac code in the bridge belongs in native_mac.mm."
fi
if grep -rnE "WaitableEvent|RunLoop|Semaphore|\.wait\(\)|DispatchQueue\.main\.sync|ScopedAllowBlocking" chromium/selancar Sources/SelancarChromium; then
  fail "A call to Chromium must not wait on the main thread. Use a callback."
fi
if grep -rlE "import (AppKit|SwiftUI|WebKit)" Sources/SelancarCore; then
  fail "SelancarCore must stay free of interface frameworks."
fi
scripts/core.sh
swift build --disable-keychain
