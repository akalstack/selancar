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
echo "ok    an app with our certificate takes no orders, however it is started"
