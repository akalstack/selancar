#!/bin/bash
# Looks whether an app with our certificate takes orders from whoever starts it, also through a link or under another name.
#   python3 -B scripts/testing/run.py --screen scripts/check-options.sh
# The app begins empty, because a script starts it.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$(cd "${APP:-build/chromium-arm64/Selancar.app}" && pwd)"
codesign -dv "$app" 2>&1 | grep -q "^TeamIdentifier=[A-Z0-9]\{10\}$" || { echo "error: $app has no signature of a team." >&2; exit 1; }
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
# What it is called, what stands around it, and choices of macOS given as arguments.
seen="$work/seen"
start() {
  "$@" >/dev/null 2>&1 &
  id=$!
  sleep 8
  ps -Ao command | grep -F "$app/Contents" | grep -v grep >"$seen" || true
  ps -Eww -Ao command | grep -F "$app/Contents" | grep -v grep >"$seen.all" || true
  kill "$id" 2>/dev/null || true
  wait "$id" 2>/dev/null || true
}
(exec -a "--disable-features=SelancarProbe" "$app/Contents/MacOS/Selancar" --scratch) >/dev/null 2>&1 &
id=$!
sleep 8
if ps -Ao command | grep -F "$app/Contents/Frameworks" | grep -q SelancarProbe; then
  kill "$id" 2>/dev/null || true
  echo "FAIL  the name of the program reached Chromium as a switch" >&2; exit 1
fi
kill "$id" 2>/dev/null || true
wait "$id" 2>/dev/null || true
start env HTTPS_PROXY=http://probe.invalid GOOGLE_API_KEY=probe "$app/Contents/MacOS/Selancar" --scratch
if grep -F "$app/Contents/Frameworks" "$seen.all" | grep -q "probe"; then
  echo "FAIL  the environment of the starter reached Chromium's helpers" >&2; exit 1
fi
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
