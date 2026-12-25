#!/bin/bash
# Moves our changes between this repository and the Chromium source.
#   scripts/chromium/patch.sh            puts our files and patches into the source
#   scripts/chromium/patch.sh --renew    makes the source fit to this repository, and touches only what differs. It
#                                        overwrites edits made in the source, so fit.sh looks for them first
#   scripts/chromium/patch.sh --export   saves edits made in the source as patches and files here
#   scripts/chromium/patch.sh --remove   gives the source its original state back
# Our own code is a folder, src/selancar. Each patch holds the change to one Chromium file.
set -euo pipefail
# A function, so that bash has read the whole file before a long job starts.
main() {
. "$(dirname "$0")/env.sh"
patches="$repo/chromium/patches"
cd "$src"
if is_building; then echo "error: this source is being built. Wait for the end of it." >&2; exit 1; fi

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

# Every changed file is made anew beside the source, and only one that is different goes in. So a build has little to do, and
# a patch that does not fit leaves the source as it was.
renew() { # <project> <folder with patches> <empty folder>
  local patch file
  { changed "$1"; cat "$2"/*.patch 2>/dev/null | git -C "$1" apply --numstat 2>/dev/null | cut -f3 || true; } | sort -u >"$3.files"
  mkdir -p "$3"
  while read -r file; do
    mkdir -p "$3/$(dirname "$file")"
    git -C "$1" show "HEAD:$file" >"$3/$file" 2>/dev/null || rm -f "$3/$file"
  done <"$3.files"
  for patch in "$2"/*.patch; do
    [ -e "$patch" ] || continue
    (cd "$3" && GIT_CEILING_DIRECTORIES="$(dirname "$3")" git apply "$patch") || { echo "CONFLICT: $(basename "$patch")"; return 1; }
  done
}
take_over() { # <project> <folder with the new files>
  local file
  while read -r file; do
    if [ ! -e "$2/$file" ]; then rm -f "$1/$file"
    elif ! cmp -s "$2/$file" "$1/$file"; then mkdir -p "$1/$(dirname "$file")"; cat "$2/$file" >"$1/$file"; echo "$1/$file"; fi
  done <"$2.files"
}

case "${1:-}" in
  --renew)
    new="$(mktemp -d "$TMPDIR/renew.XXXXXX")"
    trap 'rm -rf "$new"' EXIT
    renew . "$patches" "$new/source"
    for project in "${inside[@]}"; do renew "$project" "$patches/$(basename "$project")" "$new/$(basename "$project")"; done
    rsync -a --delete --checksum --out-format='selancar/%n' "$repo/chromium/selancar/" selancar/
    take_over . "$new/source"
    for project in "${inside[@]}"; do take_over "$project" "$new/$(basename "$project")"; done
    belong_together "$(wanted_code)" "$(held_code)" ;;
  "")
    rsync -a --delete --checksum "$repo/chromium/selancar/" selancar/
    grep -qx /selancar .git/info/exclude 2>/dev/null || { mkdir -p .git/info; echo /selancar >> .git/info/exclude; }
    failed=0
    apply . "$patches"
    for project in "${inside[@]}"; do apply "$project" "$patches/$(basename "$project")"; done
    [ $failed -ne 0 ] || belong_together "$(wanted_code)" "$(held_code)"
    exit $failed ;;
  --export)
    rsync -a --delete --checksum selancar/ "$repo/chromium/selancar/"
    export_from . "$patches"
    for project in "${inside[@]}"; do export_from "$project" "$patches/$(basename "$project")"; done
    belong_together "$(wanted_code)" "$(held_code)"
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
