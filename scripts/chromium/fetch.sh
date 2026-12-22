#!/bin/bash
# Gets Chromium's tools and source for the version in chromium/VERSION, without history.
# Safe to run again: it continues where it stopped, and moves an existing checkout to a new version.
set -euo pipefail
# A function, so that bash has read the whole file before a long job starts.
main() {
. "$(dirname "$0")/env.sh"
check_space
cd "$CHROMIUM_ROOT"
started=$(date +%s)

if [ ! -d depot_tools/.git ]; then
  git clone --depth 1 https://chromium.googlesource.com/chromium/tools/depot_tools.git depot_tools
fi
# Creates the bundled Python and git wrappers without updating depot_tools itself.
[ -f depot_tools/python3_bin_reldir.txt ] || (cd depot_tools && "$PWD/ensure_bootstrap")
printf '{"is-googler": false, "countdown": 0, "opt-in": false, "version": 4}\n' > depot_tools/metrics.cfg

if [ -d "$src/.git" ] && [ -n "$(git -C "$src" status --porcelain --untracked-files=no --ignore-submodules=all | head -1)" ]; then
  echo "error: $src has changes. Run scripts/chromium/patch.sh --remove first." >&2
  exit 1
fi

cat > .gclient <<G
solutions = [{
  "name": "src",
  "url": "https://chromium.googlesource.com/chromium/src.git@refs/tags/$CHROMIUM_VERSION",
  "managed": False,
  "custom_deps": {},
  "custom_vars": {"checkout_pgo_profiles": False},
}]
target_os = ["mac"]
target_os_only = True
target_cpu = ["arm64", "x64"]
target_cpu_only = True
G
# The main repository, one commit deep. gclient does not update a source folder it did not finish.
tag="refs/tags/$CHROMIUM_VERSION"
if [ ! -d "$src/.git" ]; then
  git init --quiet "$src"
  git -C "$src" remote add origin https://chromium.googlesource.com/chromium/src.git
fi
if ! git -C "$src" rev-parse --verify --quiet "$tag^{commit}" >/dev/null; then
  for try in 1 2 3; do
    guarded git -C "$src" -c gc.auto=0 fetch --quiet --depth 1 origin "+$tag:$tag" && break
    [ $try = 3 ] && exit 1
  done
fi
if [ "$(git -C "$src" rev-parse --verify --quiet HEAD || true)" != "$(git -C "$src" rev-parse "$tag^{commit}")" ]; then
  guarded git -C "$src" -c advice.detachedHead=false checkout --force --quiet "$tag"
fi
echo "Main source ready after $(( ($(date +%s) - started) / 60 )) minutes."
guarded gclient sync --no-history --nohooks --delete_unversioned_trees --force --jobs 4
guarded gclient runhooks --jobs 2

# Apple ships the Metal compiler apart from Xcode. xcodebuild installs it for the whole system even
# when it only has to save a copy, so that install is removed again unless it was there before.
if ! ls "$CHROMIUM_ROOT"/metal-download/*/Restore/*.dmg >/dev/null 2>&1; then
  had="$(xcodebuild -showComponent MetalToolchain 2>/dev/null | awk '/^Status/ {print $2}')"
  xcodebuild -downloadComponent MetalToolchain -exportPath "$CHROMIUM_ROOT/metal-download"
  [ "$had" = installed ] || xcodebuild -deleteComponent MetalToolchain
fi
echo "Chromium $CHROMIUM_VERSION is ready after $(( ($(date +%s) - started) / 60 )) minutes, $(du -sg "$src" | cut -f1) GB."
}
main "$@"; exit
