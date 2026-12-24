#!/bin/sh
# Signs an app from the inside out: everything nested first, the app itself last.
#   scripts/sign.sh build/Selancar.app
# Without SELANCAR_SIGN_IDENTITY it is only signed for this Mac.
#
# scripts/with-signature.sh sets that and SELANCAR_SIGN_KEYCHAIN, where the certificate is.
# SELANCAR_SIGN_SKIP names a part that is signed already.
# SELANCAR_SIGN_TIME=none leaves out Apple's time stamp, for builds that stay on this Mac.
#
# It finds nested apps, frameworks and programs by itself, so Chromium's framework and helper apps need nothing new here.
# A part that needs special rights gets them from Resources/Entitlements/<its name>.entitlements.
set -eu
here="$(cd "$(dirname "$0")/.." && pwd)"
app="$1"
identity="${SELANCAR_SIGN_IDENTITY:--}"

sign() {
  name="$(basename "$1")"
  rights="$here/Resources/Entitlements/${name%.*}.entitlements"
  set -- "$1" --force --sign "$identity"
  # Notarization asks for the hardened runtime and a time. Neither works without a real identity.
  if [ "$identity" != - ]; then
    set -- "$@" --options runtime "--timestamp${SELANCAR_SIGN_TIME:+=$SELANCAR_SIGN_TIME}"
    if [ -n "${SELANCAR_SIGN_KEYCHAIN:-}" ]; then set -- "$@" --keychain "$SELANCAR_SIGN_KEYCHAIN"; fi
    if [ -f "$rights" ]; then set -- "$@" --entitlements "$rights"; fi
  fi
  part="$1"; shift
  # It is only worth reading when it fails.
  said="$(codesign "$@" "$part" 2>&1)" || { echo "error: could not sign $part: $said" >&2; return 1; }
}

# The deepest come first. Programs that belong to a bundle are signed with it, loose ones by themselves.
{
  find "$app/Contents" -type d \( -name "*.app" -o -name "*.framework" -o -name "*.xpc" -o -name "*.bundle" \)
  find "$app/Contents" -type f \( -perm -u+x -o -name "*.dylib" \) ! -path "*/MacOS/*" | while IFS= read -r file; do
    # The main program of a framework has its name.
    case "$file" in *"/$(basename "$file").framework/"*) continue ;; esac
    if file -b "$file" | grep -q "Mach-O"; then echo "$file"; fi
  done
} | { if [ -n "${SELANCAR_SIGN_SKIP:-}" ]; then grep -vF "/$SELANCAR_SIGN_SKIP"; else cat; fi; } |
  awk '{ print gsub("/", "/") "\t" $0 }' | sort -rn | cut -f2- | while IFS= read -r part; do sign "$part" || exit 1; done
sign "$app"
codesign --verify --deep --strict "$app"
