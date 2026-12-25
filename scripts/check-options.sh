#!/bin/bash
# Looks whether an app with our certificate takes orders from whoever starts it, also through a link or under another name.
#   python3 -B scripts/testing/run.py --screen scripts/check-options.sh
# The app begins empty, because a script starts it.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$(cd "${APP:-build/chromium-arm64/Selancar.app}" && pwd)"
grep -q "^TeamIdentifier=[A-Z0-9]\{10\}$" <<<"$(codesign -dv "$app" 2>&1)" || { echo "error: $app has no signature of a team." >&2; exit 1; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

ln -s "$app" "$work/link"
ln -s "$app" "$work/Selancar.APP"
for path in "$app" "$work/link" "$work/Selancar.APP"; do
  # With options it would make this folder, play the steps and quit.
  "$path/Contents/MacOS/Selancar" --data "$work/data" --steps "wait:1;quit" >/dev/null 2>&1 &
  id=$!
  sleep 8
  alive=no
  kill -0 "$id" 2>/dev/null && alive=yes
  kill "$id" 2>/dev/null || true
  wait "$id" 2>/dev/null || true
  [ "$alive" = yes ] && [ ! -e "$work/data" ] || { echo "FAIL  the app took options, started as $(basename "$path")" >&2; exit 1; }
done
# What it is called, what stands around it, and choices of macOS given as arguments: none of it may reach Chromium.
seen="$work/seen"
start() {
  "$@" >/dev/null 2>&1 &
  id=$!
  # Without one of Chromium's helpers there is nothing to look at.
  for _ in $(seq 1 60); do
    ps -Eww -Ao command | grep -F "$app/Contents/Frameworks" | grep -v grep >"$seen" || true
    [ -s "$seen" ] && break
    sleep 0.5
  done
  sleep 2
  ps -Eww -Ao command | grep -F "$app/Contents/Frameworks" | grep -v grep >"$seen" || true
  kill "$id" 2>/dev/null || true
  wait "$id" 2>/dev/null || true
  [ -s "$seen" ] || { echo "FAIL  Chromium did not start, so nothing was seen" >&2; exit 1; }
  if grep -qi "probe" "$seen"; then echo "FAIL  what the starter gave reached Chromium: $1" >&2; exit 1; fi
}
named() { exec -a "--disable-features=SelancarProbe" "$app/Contents/MacOS/Selancar" --scratch; }
start named
start env HTTPS_PROXY=http://probe.invalid GOOGLE_API_KEY=probe "$app/Contents/MacOS/Selancar" --scratch
start "$app/Contents/MacOS/Selancar" --scratch -AppleLanguages "(probe)" -SelancarProbe yes
for name in CFProcessPath CFFIXED_USER_HOME; do
  env "$name=$work" "$app/Contents/MacOS/Selancar" --scratch >/dev/null 2>&1 &
  id=$!
  sleep 5
  if kill -0 "$id" 2>/dev/null; then
    kill "$id"; echo "FAIL  the app runs although $name leads it elsewhere" >&2; exit 1
  fi
  wait "$id" 2>/dev/null || true
done
echo "ok    an app with our certificate takes no orders, however it is started"
