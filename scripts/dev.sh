#!/bin/sh
# Builds a debug app and runs it. Quit with Cmd+Q or Ctrl+C.
#
# With a finished Chromium in CHROMIUM_ROOT that fits to this code, the app runs on it. Otherwise, and with --webkit, it
# uses WebKit. This never builds Chromium.
#
# "--my-data" opens the data of the person, and only when a person typed this into a terminal. A script or an AI gets an
# empty folder, see Sources/SelancarCore/Storage/Starter.swift.
set -eu
cd "$(dirname "$0")/.."
scripts/build.sh --debug

plain=build/Selancar.app/Contents/MacOS/Selancar
for word in "$@"; do [ "$word" != --webkit ] || exec "$plain" --my-data "$@"; done
out="${CHROMIUM_ROOT:-/Volumes/Drive/DeveloperData/selancar-chromium}/src/out/arm64"
wanted="$(sed -n 's/^#define SELANCAR_BRIDGE_VERSION //p' chromium/selancar/public/selancar_bridge.h)"
has="$(cat "$out/selancar-bridge-version" 2>/dev/null || true)"
if [ "$has" != "$wanted" ]; then
  if [ -d "$out/Chromium.app" ]; then
    echo "The Chromium in $out does not fit to this code (it has bridge ${has:-from an unfinished build}, this needs $wanted)."
  else
    echo "There is no Chromium in $out."
  fi
  echo "So pages are shown with WebKit. How to get one: docs/chromium.md"
  exec "$plain" --my-data "$@"
fi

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
