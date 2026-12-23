#!/bin/bash
# Runs a command that can sign with the real certificate:
#   scripts/with-signature.sh scripts/chromium/bundle.sh arm64
#
# The certificate goes into a keychain that exists only while the command runs. The login keychain is never touched, and
# nothing asks for a password. SELANCAR_SIGNING_FOLDER holds developer-id.p12 and p12-password. It lies outside of the
# repository and stays there.
set -euo pipefail
folder="${SELANCAR_SIGNING_FOLDER:-$HOME/.ramu-signing/apple}"
[ $# -gt 0 ] || { echo "usage: scripts/with-signature.sh <command>" >&2; exit 1; }
for file in developer-id.p12 p12-password; do
  [ -r "$folder/$file" ] || { echo "error: $folder/$file is missing. SELANCAR_SIGNING_FOLDER says where it is." >&2; exit 1; }
done

work="$(mktemp -d)"
keychain="$work/signing.keychain-db"
# As it was before. Making a keychain can add it to the list that every app searches.
list=(); while IFS= read -r line; do [ -z "$line" ] || list+=("$line"); done \
  <<<"$(security list-keychains -d user | sed -e 's/^ *"//' -e 's/"$//')"
finish() {
  security delete-keychain "$keychain" 2>/dev/null || true
  security list-keychains -d user -s "${list[@]}"
  rm -rf "$work"
}
trap finish EXIT
trap 'exit 130' INT TERM

# Passwords go through a pipe. As an argument every program on this Mac could read them.
own="$(openssl rand -hex 24)"
quoted() { sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' <<<"$1"; }
{
  echo "create-keychain -p \"$own\" \"$keychain\""
  echo "set-keychain-settings -t 7200 \"$keychain\""
  echo "unlock-keychain -p \"$own\" \"$keychain\""
  echo "import \"$folder/developer-id.p12\" -k \"$keychain\" -f pkcs12 -T /usr/bin/codesign -P \"$(quoted "$(cat "$folder/p12-password")")\""
  echo "set-key-partition-list -S apple-tool:,apple: -s -k \"$own\" \"$keychain\""
} | security -i >/dev/null 2>"$work/said" || true

identity="$(security find-identity -v -p codesigning "$keychain" | sed -n 's/.*"\(Developer ID Application: .*\)"$/\1/p' | head -1)"
[ -n "$identity" ] || { echo "error: there is no usable Developer ID certificate in $folder." >&2; exit 1; }
# codesign finds the certificates between ours and Apple's only in this list.
security list-keychains -d user -s "${list[@]}" "$keychain"
SELANCAR_SIGN_IDENTITY="$identity" SELANCAR_SIGN_KEYCHAIN="$keychain" "$@"
