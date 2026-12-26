#!/bin/bash
# Looks whether what Chromium locks with its key in the real Keychain can be read after a restart, without a question from
# macOS. Then it looks whether another program gets into the part of the Keychain that holds Always Here. Needs the app signed with our certificate:
#   SELANCAR_TAKES_OPTIONS=1 SELANCAR_SIGN_TIME=none scripts/with-signature.sh scripts/chromium/bundle.sh arm64
#   python3 -B scripts/testing/run.py --screen scripts/check-keychain.sh
# The profile is made up and deleted afterwards, and so is the app: it takes orders of whoever starts it. The key "Selancar Safe Storage" stays: it is the one of the app.
set -euo pipefail
cd "$(dirname "$0")/.."
app="${APP:-build/chromium-arm64/Selancar.app}"
# Not through a pipe: grep ends at the first match, and codesign would sometimes count as failed for that.
grep -q "^TeamIdentifier=[A-Z0-9]\{10\}$" <<<"$(codesign -dv "$app" 2>&1)" || { echo "error: $app has no signature of a team." >&2; exit 1; }

[ "$(plutil -extract SelancarTakesOptions raw "$app/Contents/Info.plist" 2>/dev/null)" = true ] || {
  echo "error: $app takes no options, see the first lines of this script." >&2; exit 1; }

port=8127
work="$(mktemp -d)"
python3 Tools/demo/server.py $port >/dev/null 2>&1 &
server=$!
# It takes orders and has the real rights, so it never stays behind.
finish() { rm -rf "$app"; kill "$server" 2>/dev/null || true; wait "$server" 2>/dev/null || true; rm -rf "$work"; }
trap finish EXIT

run() {
  "$app/Contents/MacOS/Selancar" --scratch --real-keychain --user-data-dir="$work/profile" --steps "$1" >"$work/said" 2>/dev/null &
  local app_id=$! tries=0
  while kill -0 "$app_id" 2>/dev/null; do
    tries=$((tries + 1))
    # A step takes 5 to 25 s, depending on what else the Mac does.
    [ "$tries" -lt 180 ] || { kill "$app_id"; echo "FAIL  the app did not end. Does macOS ask for the Keychain?" >&2; exit 1; }
    sleep 0.5
  done
}
visit() {
  run "wait:1;open:http://127.0.0.1:$port/cookie;wait:3;print;quit"
  grep -q "page .* Cookie $1 " "$work/said" || { echo "FAIL  the cookie should be there: $1" >&2; exit 1; }
}
visit no
locked="$(sqlite3 "file:$work/profile/Default/Cookies?immutable=1" "select count(*) from cookies where value = '' and substr(encrypted_value, 1, 3) = x'763131'")"
[ "$locked" -gt 0 ] || { echo "FAIL  the cookie is not locked with the key" >&2; exit 1; }
visit yes
echo "ok    a cookie is locked with the key of the Keychain, and still readable after a restart"

# The parts that only Selancar may use. A made-up entry goes in, others try to reach it, and it has to be there unchanged.
rights="$(codesign -d --entitlements - --xml "$app" 2>/dev/null)"
swiftc -o "$work/stranger" scripts/keychain-stranger.swift
stranger() {
  "$work/stranger" "$group" >"$work/tried" 2>/dev/null || true
  if grep "GOT IN" "$work/tried" >&2; then echo "FAIL  $1 got in" >&2; exit 1; fi
}
guarded() {
  run "wait:1;guarded:$1,$part;quit"
  grep -q "^guarded $2$" "$work/said" || { echo "FAIL  $part: $3" >&2; exit 1; }
}
for part in sign-in webauthn; do
  group="$(plutil -extract keychain-access-groups json -o - - <<<"$rights" 2>/dev/null | tr -d '[]"' | tr ',' '\n' | grep "\.$part$")" || {
    echo "FAIL  the app was signed without its part of the Keychain for $part, see docs/releasing.md" >&2; exit 1; }
  guarded write Harbour "Selancar cannot use its own part of the Keychain"
  codesign --force --sign - "$work/stranger" 2>/dev/null
  stranger "another program"
  [ "$(grep -c "^refused" "$work/tried")" = 5 ] || { echo "FAIL  the other program did not try everything" >&2; exit 1; }
  # It says itself that it may. macOS has to end it, because it has no profile.
  plutil -create xml1 "$work/claim"
  plutil -insert keychain-access-groups -json "[\"$group\"]" "$work/claim"
  codesign --force --sign - --entitlements "$work/claim" "$work/stranger" 2>/dev/null
  stranger "a program that claims the right for itself"
  guarded read Harbour "the entry was changed"
  guarded remove nothing "the entry could not be removed"
done
echo "ok    another program can neither read nor write what only Selancar may use"

# The passkeys of this Mac, on a made-up page that does not want to know who is there, so nobody has to touch anything.
page="http://localhost:$port/passkey"
says() { grep -q "$1" "$work/said" || { echo "FAIL  $2" >&2; grep "passkey\|  page" "$work/said" >&2 || true; exit 1; }; }
trap 'run "wait:1;passkey:delete;quit" || true; finish' EXIT
run "wait:1;open:$page?make;wait:2;passkey:offers;passkey:agree;print;passkey:list;quit"
says "passkey offers this Mac" "this Mac is not one of the choices for a new passkey"
says "passkey card says it stays here" "nobody says that the passkey stays on this Mac"
says "page .* Passkey made " "no passkey was made"
run "wait:1;passkey:list;open:$page?use;wait:2;passkey:agree;print;quit"
says "passkeys 1 .*localhost ann" "the passkey is not in the list after a restart"
says "page .* Passkey used " "the passkey does not sign in after a restart"
echo "ok    a passkey is made on this Mac, listed, and signs in after a restart"
run "wait:1;open:$page?use;wait:2;passkey:offers;passkey:ai;wait:3;passkey:offers;quit"
[ "$(grep "^passkey offers" "$work/said" | tr '\n' ',')" = "passkey offers this Mac,passkey offers no Mac," ] ||
  { echo "FAIL  the person or AI got the wrong choices: $(grep "^passkey offers" "$work/said")" >&2; exit 1; }
run "wait:1;privately:$page?make;wait:3;passkey:offers;passkey:agree;print;passkey:list;quit"
says "passkey offers no Mac" "a private window offers to make a passkey on this Mac"
says "passkeys 1 " "a private window has made a passkey"
echo "ok    no page of AI uses one, and no private window makes one"
run "wait:1;passkey:delete;passkey:list;quit"
says "passkeys 0 " "the passkeys could not be deleted"
trap finish EXIT
echo "ok    and none is left after they were deleted"
echo "The app that was checked is deleted, because other programs could give it orders. Build it again with make build."
