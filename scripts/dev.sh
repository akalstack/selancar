#!/bin/sh
# Builds a debug app and runs it. Quit with Cmd+Q or Ctrl+C.
#
# With a finished Chromium in CHROMIUM_ROOT the app runs on it. When that is not from this code, a small change is built
# first, and for a large one this says what to run and stops, see scripts/chromium/fit.sh. Without a Chromium, and with
# --webkit, the app uses WebKit. An old engine is never used without a word.
#
# "--my-data" opens the data of the person, and only when a person typed this into a terminal. A script or an AI gets an
# empty folder, see Sources/SelancarCore/Storage/Starter.swift.
set -eu
cd "$(dirname "$0")/.."
plain=build/Selancar.app/Contents/MacOS/Selancar
webkit() { scripts/build.sh --debug; exec "$plain" --my-data "$@"; }
for word in "$@"; do [ "$word" != --webkit ] || webkit "$@"; done
out="${CHROMIUM_ROOT:-/Volumes/Drive/DeveloperData/selancar-chromium}/src/out/arm64"
fits=0; scripts/chromium/fit.sh arm64 || fits=$?
if [ "$fits" = 3 ]; then
  echo "So pages are shown with WebKit. How to get one: docs/chromium.md"
  webkit "$@"
fi
[ "$fits" = 0 ] || exit "$fits"
scripts/build.sh --debug
wanted="$(cat "$out/selancar-made-from")"

app=build/chromium-dev/Selancar.app
mark=build/chromium-dev/made-from
# Which build it is, and who signed it.
sign="$PWD/scripts/with-signature.sh"; folder="${SELANCAR_SIGNING_FOLDER:-$HOME/.ramu-signing/apple}"
# With options it is for trying something. Our certificate would take them away, and opens what the person keeps.
for word in "$@"; do case "$word" in --scratch|--webkit|--my-data|http*) ;; *) tries=1 ;; esac; done
if [ -n "${tries:-}" ]; then
  sign=env app=build/chromium-try/Selancar.app mark=build/chromium-try/made-from
elif [ ! -r "$folder/developer-id.p12" ]; then
  sign=env
  echo "Without our certificate macOS asks for the Keychain after every build. See docs/chromium.md."
fi
inside="$out/Chromium.app/Contents/Frameworks/Chromium Framework.framework/Versions/Current"
now="$(stat -f '%m %z' "$inside/Chromium Framework" "$inside"/Resources/*.pak | tr '\n' ' ')$sign $wanted"
keeps=
if [ -d "$app" ] && [ "$(cat "$mark" 2>/dev/null)" = "$now" ]; then keeps=1; fi
rm -f "$mark"
SELANCAR_SIGN_TIME=none SELANCAR_BUNDLE="$app" SELANCAR_KEEP_CHROMIUM="$keeps" "$sign" scripts/chromium/bundle.sh arm64
echo "$now" > "$mark"
exec "$app/Contents/MacOS/Selancar" --my-data "$@"
