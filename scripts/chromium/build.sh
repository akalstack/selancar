#!/bin/bash
# Builds Chromium for one architecture. Safe to stop and run again.
#   scripts/chromium/build.sh arm64|x64 [target, default chrome]
# JOBS sets how many compilers run at once. Each one needs up to 1.5 GB.
set -euo pipefail
# A function, so that bash has read the whole file before a long job starts.
main() {
. "$(dirname "$0")/env.sh"
arch="${1:?arm64 or x64}"; target="${2:-chrome}"
case "$arch" in arm64|x64) ;; *) echo "error: unknown architecture $arch" >&2; exit 1;; esac
jobs="${JOBS:-4}"
out="out/$arch"
cd "$src"
if is_building; then echo "error: this source is being built already." >&2; exit 1; fi
echo $$ > "$CHROMIUM_ROOT/building"
trap 'rm -f "$CHROMIUM_ROOT/building"' EXIT

mkdir -p "$out"
{
  cat "$repo/chromium/args/common.gn"
  echo "target_cpu = \"$arch\""
  echo "angle_metal_toolchain_dir = \"$(metal_tools)\""
} > "$out/args.gn.new"
cmp -s "$out/args.gn.new" "$out/args.gn" && rm "$out/args.gn.new" || mv "$out/args.gn.new" "$out/args.gn"

rm -f "$out/selancar-made-from"
held="$(held_code)"
started=$(date +%s)
[ -f "$out/build.ninja" ] || gn gen "$out"
# A stop by the guard is not a failure of the build. It goes on by itself, with fewer compilers or once
# there is space again. A compiler error ends it.
for attempt in 1 2 3 4 5 6 7 8; do
  rm -f "$logs/stopped-by-guard"
  code=0
  CAN_LOWER_JOBS=""; [ "$jobs" -le 4 ] || CAN_LOWER_JOBS=1
  guarded autoninja -C "$out" -j "$jobs" ${KEEP_GOING:+-k "$KEEP_GOING"} "$target" || code=$?
  [ -f "$logs/stopped-by-guard" ] && [ $code -ne 0 ] || break
  [ "$(cat "$logs/stopped-by-guard")" != swap ] || jobs=4
  for minute in $(seq 1 120); do check_space "$CONTINUE_ABOVE" 2>/dev/null && break; sleep 60; done
done
# Says from which code it is. scripts/chromium/fit.sh reads this. While it is built, and after a failure, it is from none.
# Somebody may have edited the source meanwhile, and nobody knows then what went in.
if [ "$target" = chrome ] && [ $code -eq 0 ]; then
  if [ "$held" = "$(held_code)" ]; then echo "$held" > "$out/selancar-made-from"
  else echo "The source changed during the build, so run it once more." >&2; code=1; fi
fi
minutes=$(( ($(date +%s) - started) / 60 ))
printf '%s %s %s %s exit=%s minutes=%s jobs=%s out=%sGB\n' "$(date '+%F %T')" "$CHROMIUM_VERSION" "$arch" "$target" \
  "$code" "$minutes" "$jobs" "$(du -sg "$out" | cut -f1)" | tee -a "$logs/builds.log"
exit $code
}
main "$@"; exit
