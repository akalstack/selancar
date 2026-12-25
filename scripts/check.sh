#!/bin/sh
# Quick check: compiles the app for this Mac and keeps the layers apart.
#   scripts/check.sh             both
#   scripts/check.sh --layers    only the layers, without compiling
#   scripts/check.sh --scripts   the scripts, and that every test belongs to a group
set -eu
[ -n "${SELANCAR_GENTLE:-}" ] || exec "$(dirname "$0")/gently.sh" "$0" "$@"
cd "$(dirname "$0")/.."

fail() { echo "error: $1" >&2; exit 1; }
if [ "${1:-}" = "--scripts" ]; then
  for script in scripts/*.sh scripts/*/*.sh core/scripts/*.sh; do sh -n "$script"; done
  # Compiles in memory only, so nothing is written beside them.
  for script in scripts/*.py scripts/*/*.py Tools/demo/*.py; do
    python3 -c 'import sys; compile(open(sys.argv[1]).read(), sys.argv[1], "exec")' "$script"
  done
  python3 -B scripts/testing/run.py --check-map
  python3 -B scripts/gallery.py --check
  python3 -B scripts/languages.py --check
  exec python3 -B scripts/testing/test_run.py
fi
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
[ "${1:-}" = "--layers" ] && exit 0
scripts/core.sh
swift build --disable-keychain --jobs "$SELANCAR_JOBS"
