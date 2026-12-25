#!/bin/sh
# Puts the built Chromium into a copy of the app:
#   scripts/chromium/bundle.sh arm64|x64
# Needs build/Selancar.app (make build) and scripts/chromium/build.sh. Writes build/chromium-<arch>/Selancar.app.
#
# scripts/dev.sh sets these, to begin quickly:
#   SELANCAR_BUNDLE          another place for the app
#   SELANCAR_KEEP_CHROMIUM   the Chromium in that place is the newest and signed. Only the rest is new.
main() {
  set -eu
  cd "$(dirname "$0")/../.."
  . scripts/chromium/env.sh
  arch="${1:?arm64 or x64}"
  case "$arch" in arm64) mac_arch=arm64 ;; x64) mac_arch=x86_64 ;; *) echo "arm64 or x64" >&2; exit 1 ;; esac
  framework="$CHROMIUM_ROOT/src/out/$arch/Chromium.app/Contents/Frameworks/Chromium Framework.framework"
  [ -d "$framework" ] || { echo "error: no Chromium for $arch. Run scripts/chromium/build.sh $arch." >&2; exit 1; }

  app="${SELANCAR_BUNDLE:-build/chromium-$arch/Selancar.app}"
  keeps="${SELANCAR_KEEP_CHROMIUM:-}"
  if [ -n "$keeps" ]; then
    rm -rf "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources" "$app/Contents/Frameworks/Sparkle.framework" "$app/Contents/_CodeSignature"
    mkdir -p "$app/Contents/MacOS"
    cp -R build/Selancar.app/Contents/Frameworks/Sparkle.framework "$app/Contents/Frameworks/"
  else
    rm -rf "$app"
    mkdir -p "$app/Contents/MacOS"
    # Sparkle, for updates.
    cp -R build/Selancar.app/Contents/Frameworks "$app/Contents/Frameworks"
  fi
  cp -R build/Selancar.app/Contents/Resources "$app/Contents/Resources"
  cp -R build/Selancar.app/Contents/Helpers "$app/Contents/Helpers"
  lipo -thin "$mac_arch" build/Selancar.app/Contents/MacOS/Selancar -output "$app/Contents/MacOS/Selancar" 2>/dev/null ||
    cp build/Selancar.app/Contents/MacOS/Selancar "$app/Contents/MacOS/Selancar"
  lipo "$app/Contents/MacOS/Selancar" -verify_arch "$mac_arch" || {
    echo "error: build/Selancar.app has no $mac_arch half. Run make build." >&2; exit 1; }
  # On one APFS disk this shares the blocks instead of copying them.
  [ -n "$keeps" ] || cp -cR "$framework" "$app/Contents/Frameworks/" 2>/dev/null || cp -R "$framework" "$app/Contents/Frameworks/"

  info="$app/Contents/Info.plist"
  cp build/Selancar.app/Contents/Info.plist "$info"
  plutil -replace NSPrincipalClass -string BrowserCrApplication "$info"
  # The folder in Application Support, so Selancar never shares a profile with Chromium.
  plutil -replace CrProductDirName -string Selancar "$info"
  # Chromium's own programs belong to Selancar, so macOS and its Keychain see one app and not two.
  [ -n "$keeps" ] || find "$app/Contents/Frameworks/Chromium Framework.framework/Versions" -name Info.plist | while IFS= read -r part; do
    id="$(plutil -extract CFBundleIdentifier raw "$part" 2>/dev/null)" || continue
    case "$id" in org.chromium.Chromium*) plutil -replace CFBundleIdentifier -string "com.akalstack.selancar${id#org.chromium.Chromium}" "$part" ;; esac
  done
  SELANCAR_SIGN_SKIP="${keeps:+Chromium Framework.framework}" HOME="${SELANCAR_OWN_HOME:-$HOME}" scripts/sign.sh "$app"
  echo "Built $app"
}
main "$@"; exit
