#!/bin/bash
# Looks whether what Chromium locks with its key in the real Keychain can be read after a restart, without a question from
# macOS. Needs the app signed with our certificate:
#   SELANCAR_SIGN_TIME=none scripts/with-signature.sh scripts/chromium/bundle.sh arm64
#   python3 -B scripts/testing/run.py --screen scripts/check-keychain.sh
# The profile is made up and deleted afterwards. The key "Selancar Safe Storage" stays: it is the one of the app.
set -euo pipefail
cd "$(dirname "$0")/.."
app="${APP:-build/chromium-arm64/Selancar.app}"
codesign -dv "$app" 2>&1 | grep -q "^TeamIdentifier=[A-Z0-9]\{10\}$" || { echo "error: $app has no signature of a team." >&2; exit 1; }

port=8127
work="$(mktemp -d)"
python3 Tools/demo/server.py $port >/dev/null 2>&1 &
server=$!
finish() { kill "$server" 2>/dev/null || true; wait "$server" 2>/dev/null || true; rm -rf "$work"; }
trap finish EXIT

visit() {
  "$app/Contents/MacOS/Selancar" --scratch --real-keychain --user-data-dir="$work/profile" \
    --steps "wait:1;open:http://127.0.0.1:$port/cookie;wait:3;print;quit" >"$work/said" 2>/dev/null &
  local app_id=$! tries=0
  while kill -0 "$app_id" 2>/dev/null; do
    tries=$((tries + 1))
    [ "$tries" -lt 60 ] || { kill "$app_id"; echo "FAIL  the app did not end. Does macOS ask for the Keychain?" >&2; exit 1; }
    sleep 0.5
  done
  grep -q "page Cookie $1 " "$work/said" || { echo "FAIL  the cookie should be there: $1" >&2; exit 1; }
}
visit no
locked="$(sqlite3 "file:$work/profile/Default/Cookies?immutable=1" "select count(*) from cookies where value = '' and substr(encrypted_value, 1, 3) = x'763131'")"
[ "$locked" -gt 0 ] || { echo "FAIL  the cookie is not locked with the key" >&2; exit 1; }
visit yes
echo "ok    a cookie is locked with the key of the Keychain, and still readable after a restart"
