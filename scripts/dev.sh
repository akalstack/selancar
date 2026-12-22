#!/bin/sh
# Builds a debug app and runs it. Quit with Cmd+Q or Ctrl+C.
set -eu
cd "$(dirname "$0")/.."
scripts/build.sh --debug
exec build/Selancar.app/Contents/MacOS/Selancar "$@"
