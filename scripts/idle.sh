#!/bin/sh
# Measures what Selancar uses while nobody touches it: seen, covered, hidden and minimized. Needs build/Selancar.app.
#   scripts/idle.sh [seconds for each] [--ai for the real AI core, unused; the pretend one without]
set -eu
cd "$(dirname "$0")/.."
time="${1:-60}"; [ $# -gt 0 ] && shift
port=8141
while nc -z 127.0.0.1 "$port" 2>/dev/null; do port=$((port + 1)); done
python3 Tools/demo/server.py "$port" >/dev/null 2>&1 & server=$!
trap 'kill $server 2>/dev/null || true' EXIT INT TERM
pages="http://127.0.0.1:$port"
# The first seconds after something changed are not idle: the logo sways twice and the cursor blinks a little.
build/Selancar.app/Contents/MacOS/Selancar --scratch --pages "$pages" "$@" --steps "seen:yes; wait:50; \
  meter:$time,a new tab; open:$pages/waves; background:$pages/page/1; background:$pages/page/2; background:$pages/page/3; \
  wait:50; animations; meter:$time,four pages; seen:no; cover; wait:3; meter:$time,covered; show; hide; wait:5; \
  meter:$time,hidden; show; wait:3; minimize; wait:5; meter:$time,minimized; quit"
