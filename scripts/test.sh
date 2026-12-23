#!/bin/sh
# Runs tests and says how long it took.
#   scripts/test.sh                 everything of the app
#   scripts/test.sh RoutineTests    only tests with this in their name, also a part of one
#   scripts/test.sh --core [name]   the same for the AI core
#
# The tests with windows run one after the other, because there is only one screen. All others run at the same time.
set -eu
cd "$(dirname "$0")/.."

part=app
[ "${1:-}" = "--core" ] && { part=core; shift; }
only="${1:-}"
log="$(mktemp -t selancar-test)"
trap 'rm -f "$log"' EXIT

run() {
  if [ "$part" = core ]; then scripts/core.sh --test ${only:+"$only"}
  elif [ -n "$only" ]; then swift test --disable-keychain --filter "$only"
  else swift test --disable-keychain
  fi
}

[ "$part" = app ] && scripts/core.sh
start=$(date +%s)
# A pipe would hide how it ended.
{ run 2>&1 && echo ok >"$log.end" || rm -f "$log.end"; } | tee "$log"
took=$(($(date +%s) - start))
ended=1
[ -f "$log.end" ] && { ended=0; rm -f "$log.end"; }

if [ -n "$only" ] && [ $ended = 0 ]; then
  if [ "$part" = core ]; then
    count=$(sed -nE 's/^test result: ok\. ([0-9]+) passed.*/\1/p' "$log" | awk '{ sum += $1 } END { print sum + 0 }')
  else
    count=$(sed -nE 's/.*Test run with ([0-9]+) test.*/\1/p' "$log" | tail -1)
  fi
  if [ "${count:-0}" = 0 ]; then
    echo "error: no test is called $only" >&2
    exit 1
  fi
fi
echo "Took $took seconds.${only:+ Only $only, so run everything once before you push.}"
exit $ended
