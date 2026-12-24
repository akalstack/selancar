#!/bin/sh
# Says whether the built Chromium decodes and encodes H.264 and AAC only with the Mac's own parts:
#   scripts/chromium/codecs.sh arm64|x64
# Those of FFmpeg and OpenH264 would need licenses of their own, see docs/chromium.md. FFmpeg may still take files apart.
main() {
  set -eu
  cd "$(dirname "$0")/../.."
  . scripts/chromium/env.sh
  arch="${1:?arm64 or x64}"
  framework="$CHROMIUM_ROOT/src/out/$arch/Chromium.app/Contents/Frameworks/Chromium Framework.framework/Chromium Framework"
  [ -f "$framework" ] || { echo "error: no Chromium for $arch. Run scripts/chromium/build.sh $arch." >&2; exit 1; }
  names="$(mktemp)"
  trap 'rm -f "$names"' EXIT
  nm "$framework" 2>/dev/null | awk '{ print $NF }' >"$names"
  # Without this one the names were taken out, and finding nothing would prove nothing.
  grep -q '^_ff_flac_decoder$' "$names" || { echo "error: the names in this build cannot be read." >&2; exit 1; }
  found="$(grep -E '^_ff_(h264|aac|aac_latm|aac_fixed|hevc|h264_[a-z]+|aac_[a-z]+)_(decoder|encoder)$|Wels|openh264rs|OpenH264VideoEncoder' "$names" |
    sort -u | head -20)" || true
  if [ -n "$found" ]; then
    echo "error: this build has decoders or encoders of its own for H.264, HEVC or AAC:" >&2
    echo "$found" >&2
    exit 1
  fi
  echo "H.264, HEVC and AAC only with the Mac's own parts."
}
main "$@"
