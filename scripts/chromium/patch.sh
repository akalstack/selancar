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

# Projects inside the source with a git of their own. Their patches are in a folder with their name.
inside=(third_party/ffmpeg)

changed() { git -C "$1" diff --name-only --ignore-submodules=all; }

apply() { # <project> <folder with patches>
  local patch name
  for patch in "$2"/*.patch; do
    [ -e "$patch" ] || continue
    name="$(basename "$patch")"
    if git -C "$1" apply --reverse --check "$patch" 2>/dev/null; then echo "ok, already there: $name"
    elif git -C "$1" apply --check "$patch" 2>/dev/null; then git -C "$1" apply "$patch"; echo "ok: $name"
    elif git -C "$1" apply -C1 --recount "$patch" 2>/dev/null; then echo "moved, check it: $name"
    else echo "CONFLICT: $name"; failed=1; fi
  done
}

export_from() { # <project> <folder for patches>
  local file
  mkdir -p "$2"; rm -f "$2"/*.patch
  changed "$1" | while read -r file; do
    git -C "$1" diff --ignore-submodules=all -- "$file" > "$2/$(echo "$file" | tr / -).patch"
  done
}

case "${1:-}" in
  "")
    rsync -a --delete --checksum "$repo/chromium/selancar/" selancar/
    grep -qx /selancar .git/info/exclude 2>/dev/null || { mkdir -p .git/info; echo /selancar >> .git/info/exclude; }
    failed=0
    apply . "$patches"
    for project in "${inside[@]}"; do apply "$project" "$patches/$(basename "$project")"; done
    exit $failed ;;
  --export)
    rsync -a --delete --checksum selancar/ "$repo/chromium/selancar/"
    export_from . "$patches"
    for project in "${inside[@]}"; do export_from "$project" "$patches/$(basename "$project")"; done
    ls "$patches" ;;
  --remove)
    for project in . "${inside[@]}"; do
      changed "$project" | while read -r file; do git -C "$project" checkout -- "$file"; done
    done
    rm -rf selancar ;;
  *) echo "error: unknown option $1" >&2; exit 1 ;;
esac
}
main "$@"; exit
