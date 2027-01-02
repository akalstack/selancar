#!/bin/sh
# Says where the folder with Chromium is: CHROMIUM_ROOT, or what this checkout was told once with
#   git config nua.chromium /a/disk/with/space/nua-chromium
# which stays on this Mac and holds for every worktree, or nua-chromium in the home folder.
here="$(dirname "$0")"
root="${CHROMIUM_ROOT:-$(git -C "$here" config --get nua.chromium 2>/dev/null || true)}"
echo "${root:-$HOME/nua-chromium}"
