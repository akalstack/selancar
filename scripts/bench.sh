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

python3 Tools/demo/server.py "${BENCH_PORT:-8125}" & server=$!
trap 'kill $server 2>/dev/null || true' EXIT INT TERM
# BENCH_ARCH=x86_64 runs the Intel half through Rosetta.
arch -"${BENCH_ARCH:-arm64}" "${APP:-build/Selancar.app}"/Contents/MacOS/Selancar --bench "$out/$name.json" --pages http://127.0.0.1:${BENCH_PORT:-8125} "$@" & app=$!
.build/debug/FrameMeter $app 90 "$out/$name.mp4" "$out/$name-frames.json" || true
wait $app
python3 scripts/bench-report.py "$out/$name"
