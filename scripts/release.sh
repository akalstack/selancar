#!/bin/sh
# Makes everything a release needs: a signed and notarized app, a dmg, updates from older versions and the feed.
#   scripts/release.sh --dry-run     without any account, to practice and to test
#   scripts/release.sh               the real one
#
# It never uploads anything. The result lies in build/release/, and docs/releasing.md says what to do with it.
#
# The real one needs these. Nothing of it belongs into the repository:
#   SELANCAR_VERSION          such as 0.2.0
#   SELANCAR_SIGN_IDENTITY    "Developer ID Application: Name (TEAM)", as `security find-identity -v -p codesigning` shows
#   SELANCAR_NOTARY_PROFILE   the name given to `xcrun notarytool store-credentials`
#   SELANCAR_KEY_FILE         the private key for updates, from scripts/update-key.swift
#   SELANCAR_UPDATE_KEY       the public key that belongs to it
#   SELANCAR_FEED_URL         https address of appcast.xml
#   SELANCAR_DOWNLOADS_URL    https address of the folder with the dmg files
# Optional:
#   SELANCAR_BUILD            a number that always grows. By default the number of commits
#   SELANCAR_OLD_RELEASES     folder with the dmg files of older versions, for small updates from them
#   SELANCAR_CHROMIUM         arm64 or x64: with our Chromium inside, which has to be built before. Each needs its own feed
#   SELANCAR_APP              an app that is built already, to try only the steps after building
set -eu
cd "$(dirname "$0")/.."

fail() { echo "error: $1" >&2; exit 1; }
step() { echo "== $1"; }
unset SELANCAR_TAKES_OPTIONS

out=build/release
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
case "${1:-}" in
--dry-run)
  dry=yes
  : "${SELANCAR_VERSION:=0.0.0}"
  SELANCAR_SIGN_IDENTITY=-
  # Made for this run, and gone with it. ".invalid" can never be a real address.
  SELANCAR_KEY_FILE="$work/key"
  SELANCAR_UPDATE_KEY="$(swift scripts/update-key.swift "$SELANCAR_KEY_FILE")"
  SELANCAR_FEED_URL=https://updates.selancar.invalid/appcast.xml
  SELANCAR_DOWNLOADS_URL=https://updates.selancar.invalid
  ;;
"")
  dry=no
  for name in VERSION SIGN_IDENTITY NOTARY_PROFILE KEY_FILE UPDATE_KEY FEED_URL DOWNLOADS_URL; do
    eval "value=\${SELANCAR_$name:-}"
    [ -n "$value" ] || fail "SELANCAR_$name is missing. To practice without an account: scripts/release.sh --dry-run"
  done
  case "$SELANCAR_FEED_URL $SELANCAR_DOWNLOADS_URL" in
  https://*" "https://*) ;;
  *) fail "Updates may only come over https." ;;
  esac
  [ -f "$SELANCAR_KEY_FILE" ] || fail "There is no key at SELANCAR_KEY_FILE."
  case "$(cd "$(dirname "$SELANCAR_KEY_FILE")" && pwd)/" in "$PWD"/*) fail "The private key must not lie in the repository." ;; esac
  [ -z "$(git status --porcelain)" ] || fail "There are changes that are not committed."
  ;;
*) fail "Unknown option $1" ;;
esac
echo "$SELANCAR_VERSION" | grep -Eq '^[0-9]+\.[0-9]+(\.[0-9]+)?$' || fail "SELANCAR_VERSION should look like 0.2.0."
: "${SELANCAR_BUILD:=$(git rev-list --count HEAD)}"
export SELANCAR_VERSION SELANCAR_BUILD SELANCAR_SIGN_IDENTITY SELANCAR_UPDATE_KEY SELANCAR_FEED_URL

notarize() {
  if [ "$dry" = yes ]; then echo "skipped: notarizing $(basename "$1") needs the Apple Developer account"; return; fi
  xcrun notarytool submit "$1" --keychain-profile "$SELANCAR_NOTARY_PROFILE" --wait
}

step "Build and sign $SELANCAR_VERSION ($SELANCAR_BUILD)"
if [ -n "${SELANCAR_APP:-}" ] && [ "$dry" = yes ]; then
  ditto "$SELANCAR_APP" "$work/Selancar.app"
  for fact in "CFBundleShortVersionString $SELANCAR_VERSION" "CFBundleVersion $SELANCAR_BUILD" \
    "SUFeedURL $SELANCAR_FEED_URL" "SUPublicEDKey $SELANCAR_UPDATE_KEY"; do
    plutil -replace "${fact%% *}" -string "${fact#* }" "$work/Selancar.app/Contents/Info.plist"
  done
  scripts/sign.sh "$work/Selancar.app"
else
  # Our Chromium for Intel needs the app for Intel too. It is not made for now.
  if [ "${SELANCAR_CHROMIUM:-}" = x64 ]; then scripts/build.sh --universal; else scripts/build.sh; fi
  built=build/Selancar.app
  if [ -n "${SELANCAR_CHROMIUM:-}" ]; then
    # It works with a home folder of its own, where the signing identity is not found. So signing comes after it.
    SELANCAR_SIGN_IDENTITY=- scripts/chromium/bundle.sh "$SELANCAR_CHROMIUM"
    built="build/chromium-$SELANCAR_CHROMIUM/Selancar.app"
  fi
  ditto "$built" "$work/Selancar.app"
  scripts/sign.sh "$work/Selancar.app"
fi
app="$work/Selancar.app"
# One that does what its starter says is only for our own checks.
if [ "$dry" = no ] && plutil -extract SelancarTakesOptions raw "$app/Contents/Info.plist" >/dev/null 2>&1; then
  fail "This app takes options of whoever starts it."
fi
# Without it everybody who updates would lose what they allowed with Always Here.
if [ "$dry" = no ] && [ ! -f "$app/Contents/embedded.provisionprofile" ]; then
  echo "error: Apple's profile is missing or does not fit the certificate. See docs/releasing.md." >&2; exit 1
fi

step "Notarize the app"
if [ "$dry" = no ]; then ditto -c -k --keepParent "$app" "$work/Selancar.zip"; fi
notarize "$work/Selancar.zip"
if [ "$dry" = no ]; then
  # So it also opens without the internet.
  xcrun stapler staple "$app"
  spctl --assess --type execute --verbose "$app"
fi

step "Make the dmg"
name="Selancar-$SELANCAR_VERSION${SELANCAR_CHROMIUM:+-$SELANCAR_CHROMIUM}.dmg"
mkdir "$work/dmg" "$work/feed" "$work/home"
mv "$app" "$work/dmg/"
ln -s /Applications "$work/dmg/Applications"
hdiutil create -quiet -volname "Selancar" -srcfolder "$work/dmg" -format ULMO -fs APFS "$work/feed/$name"
if [ "$dry" = no ]; then
  codesign --sign "$SELANCAR_SIGN_IDENTITY" --timestamp "$work/feed/$name"
  notarize "$work/feed/$name"
  xcrun stapler staple "$work/feed/$name"
fi

step "Make the feed, and small updates from older versions"
if [ -n "${SELANCAR_OLD_RELEASES:-}" ]; then cp "$SELANCAR_OLD_RELEASES"/*.dmg "$work/feed/"; fi
# The folder in the middle has the name of the checkout.
tools="$(ls -d .build/artifacts/*/Sparkle/bin)"
# It keeps unpacked copies of every version in Library/Caches. Here they go with the rest of the working folder.
CFFIXED_USER_HOME="$work/home" "$tools/generate_appcast" --ed-key-file "$SELANCAR_KEY_FILE" --download-url-prefix "${SELANCAR_DOWNLOADS_URL%/}/" \
  --maximum-deltas 3 "$work/feed"

step "Check"
"$tools/sign_update" --ed-key-file "$SELANCAR_KEY_FILE" --verify "$work/feed/appcast.xml"
grep -q "<sparkle:version>$SELANCAR_BUILD</sparkle:version>" "$work/feed/appcast.xml" || fail "The feed does not name this version."
hdiutil verify -quiet "$work/feed/$name"
rm -rf "$out"
mkdir -p "$out"
cp "$work/feed/$name" "$work/feed/appcast.xml" "$out/"
find "$work/feed" -maxdepth 1 -name "*.delta" -exec cp {} "$out/" \;
(cd "$out" && for file in *.dmg; do shasum -a 256 "$file"; done >SHA256SUMS)

ls -lh "$out" | tail -n +2 | awk '{ print "   " $5 "  " $9 }'
if [ "$dry" = yes ]; then
  echo "A dry run: it is not notarized, its key is gone, and its addresses do not exist. Do not give it to anyone."
else
  echo "Nothing was uploaded. docs/releasing.md says what comes next."
fi
