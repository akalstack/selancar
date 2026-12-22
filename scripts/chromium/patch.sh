#!/bin/bash
# Moves our changes between this repository and the Chromium source.
#   scripts/chromium/patch.sh            puts our files and patches into the source
#   scripts/chromium/patch.sh --export   saves edits made in the source as patches and files here
#   scripts/chromium/patch.sh --remove   gives the source its original state back
# Our own code is a folder, src/selancar. Each patch holds the change to one Chromium file.
set -euo pipefail
# A function, so that bash has read the whole file before a long job starts.
main() {
. "$(dirname "$0")/env.sh"
patches="$repo/chromium/patches"
cd "$src"

changed() { git diff --name-only --ignore-submodules=all; }

case "${1:-}" in
  "")
    rsync -a --delete --checksum "$repo/chromium/selancar/" selancar/
    grep -qx /selancar .git/info/exclude 2>/dev/null || { mkdir -p .git/info; echo /selancar >> .git/info/exclude; }
    failed=0
    for patch in "$patches"/*.patch; do
      [ -e "$patch" ] || continue
      name="$(basename "$patch")"
      if git apply --reverse --check "$patch" 2>/dev/null; then echo "ok, already there: $name"
      elif git apply --check "$patch" 2>/dev/null; then git apply "$patch"; echo "ok: $name"
      elif git apply -C1 --recount "$patch" 2>/dev/null; then echo "moved, check it: $name"
      else echo "CONFLICT: $name"; failed=1; fi
    done
    exit $failed ;;
  --export)
    rsync -a --delete --checksum selancar/ "$repo/chromium/selancar/"
    rm -f "$patches"/*.patch
    changed | while read -r file; do
      git diff --ignore-submodules=all -- "$file" > "$patches/$(echo "$file" | tr / -).patch"
    done
    ls "$patches" ;;
  --remove)
    changed | while read -r file; do git checkout -- "$file"; done
    rm -rf selancar ;;
  *) echo "error: unknown option $1" >&2; exit 1 ;;
esac
}
main "$@"; exit
