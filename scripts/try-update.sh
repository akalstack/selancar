#!/bin/sh
# Tries updates for real: version A runs, finds version B on a server on this Mac and becomes it, with its tabs. Then a
# wrong signature, a swapped file, a broken download and a quit in the middle of one.
#   scripts/try-update.sh [folder for pictures] [--first-day | --routines]
# The last two only try the first day of a new person, or updates while routines go on after quitting.
#
# The test app has a name of its own, so it never touches the data of a real Selancar. Its signing key is made for this
# run in a temporary folder, and everything is removed at the end.
#
# SELANCAR_APP takes an app that is built already, such as build/chromium-arm64/Selancar.app. With Chromium inside only
# the first part runs, because every copy is so big.
set -eu
cd "$(dirname "$0")/.."
[ -n "${SELANCAR_APP:-}" ] || scripts/build.sh --debug | tail -1
exec python3 Tools/demo/try_update.py "$@"
