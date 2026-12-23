#!/bin/sh
# Plays every movement, records the window and prints the frame timing.
#   scripts/bench.sh <name> [release|debug] [extra app arguments, such as --probe or --motion lighter]
# Results go to build/bench/<name>.*. Needs the Screen Recording permission for the terminal.
set -eu
cd "$(dirname "$0")/.."
name="${1:-run}"; [ $# -gt 0 ] && shift
flavor="${1:-release}"; [ $# -gt 0 ] && shift

out=build/bench
mkdir -p "$out"
swift build --product FrameMeter >/dev/null
[ "$flavor" = debug ] && scripts/build.sh --debug >/dev/null

# Another program may have the usual port, and its answer would be measured instead of our pages.
port="${BENCH_PORT:-8125}"
while nc -z 127.0.0.1 "$port" 2>/dev/null; do port=$((port + 1)); done
python3 Tools/demo/server.py "$port" & server=$!
trap 'kill $server 2>/dev/null || true' EXIT INT TERM
rm -f "$out/$name.json"
app="$(cd "${APP:-build/Selancar.app}" && pwd)"
# Opened as the Finder does it. Started from a terminal, macOS may give it less time than an app gets.
# BENCH_ARCH=x86_64 runs the Intel half through Rosetta.
open -n -F --arch "${BENCH_ARCH:-arm64}" "$app" --args \
  --bench "$PWD/$out/$name.json" --pages "http://127.0.0.1:$port" "$@"
pid=""
while [ -z "$pid" ]; do sleep 0.1; pid="$(pgrep -f "MacOS/Selancar --bench $PWD/$out/$name.json" || true)"; done
.build/debug/FrameMeter "$pid" 900 "$out/$name.mp4" "$out/$name-frames.json" || true
while kill -0 "$pid" 2>/dev/null; do sleep 0.5; done
python3 scripts/bench-report.py "$out/$name"
