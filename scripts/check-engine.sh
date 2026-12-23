#!/bin/sh
# Uses the built app to check its web engine: loading, history, typing, resizing, tabs, page control
# and crash recovery. Takes about a minute.
#   scripts/check-engine.sh <name> [extra app arguments, such as --webkit]
# APP chooses another app, such as build/chromium-arm64/Selancar.app. Results go to build/check/<name>.json.
# ENGINE_ARCH=x86_64 runs the Intel half through Rosetta.
set -eu
cd "$(dirname "$0")/.."
name="${1:-engine}"; [ $# -gt 0 ] && shift
mkdir -p build/check
python3 Tools/demo/server.py ${CHECK_PORT:-8126} & server=$!
profile="$(mktemp -d)"
trap 'kill $server 2>/dev/null || true; rm -rf "$profile"' EXIT INT TERM
# uBlock Origin Lite, unpacked. Left out when it is not there.
blocker="${AD_BLOCKER:-${CHROMIUM_ROOT:-/Volumes/Drive/DeveloperData/selancar-chromium}/extensions/ubol}"
[ -d "$blocker" ] && set -- --ad-blocker "$blocker" "$@"
# Chromium stops drawing a window that others cover, which happens to a check behind a locked screen.
set -- --disable-backgrounding-occluded-windows "$@"
arch -"${ENGINE_ARCH:-arm64}" "${APP:-build/Selancar.app}"/Contents/MacOS/Selancar --check-engine "build/check/$name.json" \
  --pages http://127.0.0.1:${CHECK_PORT:-8126} --user-data-dir="$profile" --tab-extension "$PWD/Tools/demo/extension" "$@" 2>"build/check/$name.log"
! grep -q '"isFine" : false' "build/check/$name.json"
