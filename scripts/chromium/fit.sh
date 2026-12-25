#!/bin/bash
# Makes sure that the built Chromium is from the code in chromium/ of this checkout. scripts/dev.sh asks before every start.
#   0   it is, or a small change was built just now
#   3   there is no Chromium here
#   1   it is not, and something has to be done first. What, it has said
#
# A small change is built at once. What takes hours is never begun: it says the command instead. Only a person at a terminal
# gets a build this way. A script or an AI is told what to run, because a build keeps the whole Mac busy.
set -euo pipefail
main() {
arch="${1:-arm64}"
[ -d "${CHROMIUM_ROOT:-/Volumes/Drive/DeveloperData/selancar-chromium}/src/out/$arch/Chromium.app" ] || {
  echo "There is no Chromium in ${CHROMIUM_ROOT:-/Volumes/Drive/DeveloperData/selancar-chromium}."; exit 3; }
person=1
[ -t 0 ] && [ -t 1 ] || person=
for name in AI_AGENT AGENT CI CLAUDECODE CLAUDE_CODE_ENTRYPOINT CODEX_SANDBOX CODEX_THREAD_ID CURSOR_AGENT GEMINI_CLI OPENCODE; do
  [ -z "${!name:-}" ] || person=
done
[ -z "${SELANCAR_BUILDS_ENGINE:-}" ] || person=1

. "$(dirname "$0")/env.sh"
out="$src/out/$arch"
wanted="$(wanted_code)"
made="$(cat "$out/selancar-made-from" 2>/dev/null || true)"
[ -z "$made" ] || ! grep -qx "$wanted $made" "$pairs" 2>/dev/null || exit 0

old="The Chromium in $CHROMIUM_ROOT is not from this code."
other="Until then: make dev ARGS=--webkit"
stop() { printf '%s\n' "$old" "$@" "$other" >&2; exit 1; }
again="scripts/chromium/patch.sh --renew && scripts/chromium/build.sh $arch"

if is_building; then stop "It is being built right now. Start again when that is done."; fi
. "$src/chrome/VERSION"
if [ "$MAJOR.$MINOR.$BUILD.$PATCH" != "$CHROMIUM_VERSION" ]; then
  stop "This code wants version $CHROMIUM_VERSION, it has $MAJOR.$MINOR.$BUILD.$PATCH. That is a full build and takes hours:" \
    "  scripts/chromium/fetch.sh && $again"
fi
if ! head -n "$(wc -l <"$repo/chromium/args/common.gn")" "$out/args.gn" 2>/dev/null | cmp -s - "$repo/chromium/args/common.gn"; then
  stop "Its settings (chromium/args) changed. That is a full build and takes hours:" "  $again"
fi
held="$(held_code)"
if ! grep -q " $held\$" "$pairs" 2>/dev/null; then
  stop "Its source has edits that are not saved in any checkout, so nothing was changed there. Save them first:" \
    "  scripts/chromium/patch.sh --export"
fi
if [ -z "$person" ]; then
  stop "Only a person at a terminal starts a build with make dev. By hand:" "  $again"
fi

if ! grep -qx "$wanted $held" "$pairs"; then
  "$repo/scripts/chromium/patch.sh" --renew >"$logs/renew.log" 2>&1 || {
    grep CONFLICT "$logs/renew.log" >&2 || tail -3 "$logs/renew.log" >&2
    stop "Our changes do not fit into its source, which is as it was. See docs/chromium.md"; }
  # The number of steps below is only right with the newest build files.
  if grep -qE "\.gni?$" "$logs/renew.log"; then
    (cd "$src" && gn gen "out/$arch" >"$logs/gn.log" 2>&1) || { tail -5 "$logs/gn.log" >&2; stop "Its build files have a mistake."; }
  fi
fi
steps="$(cd "$src" && "${SISO:-third_party/siso/cipd/siso}" ninja -C "out/$arch" -n -offline chrome 2>&1 | tr '\r' '\n' |
  sed -n 's/.* Build Succeeded: \([0-9]*\) steps.*/\1/p' | tail -1)"
if [ -z "$steps" ]; then stop "Nobody can say how much there is to build. By hand:" "  $again"; fi
if [ "$steps" -gt "${SELANCAR_SMALL_BUILD:-300}" ]; then
  stop "$steps parts of it have to be built, which can take hours:" "  $again"
fi
echo "Our Chromium changed. Building $steps parts of it and what depends on them, about $((steps / 25 + 2)) minutes."
"$repo/scripts/chromium/build.sh" "$arch" >"$logs/fit.log" 2>&1 || {
  grep -E "error" "$logs/fit.log" | head -10 >&2
  stop "The build failed. Everything it said: $logs/fit.log"; }
made="$(cat "$out/selancar-made-from" 2>/dev/null || true)"
[ -n "$made" ] && grep -qx "$wanted $made" "$pairs" || stop "It was built, but the code changed meanwhile. Start again."
}
main "$@"; exit
