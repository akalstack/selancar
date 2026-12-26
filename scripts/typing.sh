#!/bin/sh
# Types in every input of the built app and prints how long the letters took. About two minutes.
#   scripts/typing.sh <name> [--much] [--busy] [--only address,chat]
# APP chooses another app. Results go to build/typing/<name>.json. A letter is late after two frames.
set -eu
cd "$(dirname "$0")/.."
name="${1:-typing}"; [ $# -gt 0 ] && shift
out=build/typing
mkdir -p "$out"
port=8127
while nc -z 127.0.0.1 "$port" 2>/dev/null; do port=$((port + 1)); done
python3 Tools/demo/server.py "$port" & server=$!
# macOS starts nothing whose log would lie on another disk, so it is written here first.
said="$(mktemp -d)"
trap 'kill $server 2>/dev/null || true; rm -rf "$said"' EXIT INT TERM
app="$(cd "${APP:-build/Selancar.app}" && pwd)"
rm -f "$out/$name.json" "$out/$name.log"
# Opened as the Finder does it, see bench.sh. The first time macOS checks the app, and `open` may give up before that ends.
open -n -F -o "$said/log" --stderr "$said/log" "$app" --args \
  --type-bench "$PWD/$out/$name.json" --pages "http://127.0.0.1:$port" "$@" || true
pid=""; tries=0
while [ -z "$pid" ] && [ ! -s "$out/$name.json" ]; do
  tries=$((tries + 1)); [ "$tries" -le 300 ] || { echo "The app did not start."; exit 1; }
  sleep 0.1; pid="$(pgrep -f "MacOS/Selancar --type-bench $PWD/$out/$name.json" || true)"
done
while [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; do sleep 0.2; done
cp "$said/log" "$out/$name.log" 2>/dev/null && cat "$out/$name.log"
[ -s "$out/$name.json" ]
