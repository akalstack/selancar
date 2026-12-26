#!/bin/sh
# Builds build/Selancar.app.
#   scripts/build.sh                release, for Apple silicon
#   scripts/build.sh --universal    release, for Intel too
#   scripts/build.sh --debug        debug, this Mac only
# Everything is written inside the project folder.
#
# scripts/release.sh and scripts/try-update.sh set these. Without them the app is for this Mac only and never looks for
# updates:
#   SELANCAR_VERSION, SELANCAR_BUILD             "0.2.0" and a number that always grows
#   SELANCAR_FEED_URL, SELANCAR_UPDATE_KEY       where updates are listed, and the public key that must have signed them
#   SELANCAR_SAFE_BROWSING_KEY                   Google's key for its list of dangerous sites
#   SELANCAR_SIGN_IDENTITY                       "Developer ID Application: ..."
set -eu
[ -n "${SELANCAR_GENTLE:-}" ] || exec "$(dirname "$0")/gently.sh" "$0" "$@"
cd "$(dirname "$0")/.."

archs=arm64
core=--silicon
case "${1:-}" in
--universal) archs="arm64 x86_64"; core=--universal ;;
--debug) core= ;;
esac
scripts/core.sh $core
app=build/Selancar.app
if [ "${1:-}" = "--debug" ]; then
  scripts/swift.sh --product Selancar
  built="$(swift build --show-bin-path)"
  binary="$built/Selancar"
else
  # One architecture at a time, then joined. This needs less memory than building both at once.
  for arch in $archs; do
    swift build --disable-keychain --jobs "$SELANCAR_JOBS" -c release --product Selancar --arch "$arch" --scratch-path ".build/release-$arch"
  done
  built="$(swift build -c release --arch arm64 --scratch-path .build/release-arm64 --show-bin-path)"
  binary="$built/Selancar"
  if [ "$archs" != arm64 ]; then
    binary=.build/Selancar-universal
    lipo -create -output "$binary" "$built/Selancar" \
      "$(swift build -c release --arch x86_64 --scratch-path .build/release-x86_64 --show-bin-path)/Selancar"
  fi
fi

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks" "$app/Contents/Helpers"
cp "$binary" "$app/Contents/MacOS/Selancar"
cp Resources/Info.plist "$app/Contents/Info.plist"
# The program that other AI apps on this Mac start to work in Selancar.
cp core/SelancarAI/SelancarAIFFI.xcframework/selancar-mcp "$app/Contents/Helpers/"
# The icon, straight from the logo files. Assets.car is for macOS 26 and later, the .icns for older.
cp design/logo/final/Assets.car design/logo/final/Selancar.icns "$app/Contents/Resources/"
# The same as a picture, for the icon in other colors while the app runs.
cp design/logo/final/icon-1024.png "$app/Contents/Resources/Icon.png"
# The font of the greeting, with its license beside it.
cp -R Resources/Fonts "$app/Contents/Resources/"
# The marks of the AI services, with their note.
cp -R Resources/Providers "$app/Contents/Resources/"
# The icons of the services in the Gallery, with their note.
cp -R Resources/Services "$app/Contents/Resources/"
cp -R Resources/Search "$app/Contents/Resources/"
# The lists of ads and trackers, with their licenses. Newer ones are fetched.
cp -R Resources/Blocking "$app/Contents/Resources/"
# The paintings of the ready themes, with their note.
cp -R Resources/Themes "$app/Contents/Resources/"
# The languages, and what macOS asks in our name in each of them.
python3 -B scripts/languages.py --bundle "$app/Contents/Resources"
# What the Gallery begins with.
cp gallery/gallery.json "$app/Contents/Resources/"
# Players that need the protected playback of the system. A newer one comes from the repository.
cp lists/protected-playback.json "$app/Contents/Resources/"
# Updates. The parts for sandboxed apps and for building against it are not needed in the app.
sparkle="$app/Contents/Frameworks/Sparkle.framework"
cp -R "$built/Sparkle.framework" "$sparkle"
for part in XPCServices Headers PrivateHeaders Modules; do rm -rf "$sparkle/$part" "$sparkle/Versions/B/$part"; done
cp .build/artifacts/*/Sparkle/LICENSE "$app/Contents/Resources/Sparkle-LICENSE.txt"

plutil -replace SelancarTakesOptions -bool yes "$app/Contents/Info.plist"
set_fact() { plutil -replace "$1" -string "$2" "$app/Contents/Info.plist"; }
[ -z "${SELANCAR_VERSION:-}" ] || set_fact CFBundleShortVersionString "$SELANCAR_VERSION"
[ -z "${SELANCAR_BUILD:-}" ] || set_fact CFBundleVersion "$SELANCAR_BUILD"
if [ -n "${SELANCAR_FEED_URL:-}" ] && [ -n "${SELANCAR_UPDATE_KEY:-}" ]; then
  set_fact SUFeedURL "$SELANCAR_FEED_URL"
  set_fact SUPublicEDKey "$SELANCAR_UPDATE_KEY"
fi
if [ -n "${SELANCAR_SAFE_BROWSING_KEY:-}" ]; then
  set_fact SelancarSafeBrowsingKey "$SELANCAR_SAFE_BROWSING_KEY"
else
  echo "Without SELANCAR_SAFE_BROWSING_KEY this build cannot warn of dangerous sites and files (docs/releasing.md)."
fi

scripts/sign.sh "$app"
echo "Built $app ($(lipo -archs "$app/Contents/MacOS/Selancar"))"
