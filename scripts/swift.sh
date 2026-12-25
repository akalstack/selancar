#!/bin/sh
# "swift build" for debug builds, with one cache of compiled files for all checkouts of this Mac.
#   scripts/swift.sh [arguments of swift build]
# check.sh, build.sh --debug and the tests all build with this, so what one of them built the others do not build again.
#
# The cache is the compiler's own. It finds a file by a hash of everything that goes into it: the source, all it
# imports, the flags and the compiler. So a checkout can only get what it would have compiled itself. For that, the
# folder of the checkout must not be part of what is compiled: the compiler calls it "/^src", also in #filePath, and
# Sources/SelancarLanguage/SourceFile.swift finds the real one. SELANCAR_CACHE=off builds without it.
#
# Swift before 6.4 builds without it: its build system has no cache, and with "/^src" it does not find its own files.
set -eu
cd "$(dirname "$0")/.."
here="$(pwd -P)"
if [ "${SELANCAR_CACHE:-}" != off ]; then
  case "$(swift --version 2>/dev/null)" in *"Swift version 6."[0-3]*) SELANCAR_CACHE=off ;; esac
fi
if [ "${SELANCAR_CACHE:-}" != off ]; then
  if [ -z "${SELANCAR_CACHE:-}" ]; then
    kept="$(git config selancar.rust 2>/dev/null || true)"
    if [ -n "$kept" ] && [ -d "$kept" ]; then SELANCAR_CACHE="$kept/swift"; else SELANCAR_CACHE="$HOME/Library/Caches/selancar-swift"; fi
  fi
  mkdir -p "$SELANCAR_CACHE"
  # The cache cannot use the list of files in the SDK that is made for each checkout.
  export EnableSwiftCachingByDefault=1 EnableClangCachingByDefault=1 EnableSDKStatCaching=0
  export CompilationCachingCASPath="$SELANCAR_CACHE" CompilationCachingDiskSizeLimit="${SELANCAR_CACHE_SIZE:-4G}"
  set -- "$@" -Xswiftc -scanner-prefix-map -Xswiftc "$here=/^src" -Xswiftc -file-compilation-dir -Xswiftc "/^src"
fi
# When two checkouts compile the same file at the same moment, the second one ends with "cache poisoned": both are fine,
# but they are not the same to the last bit. Going on takes the one that is there.
said="$(mktemp -t selancar-build)"
trap 'rm -f "$said" "$said.end"' EXIT
for turn in 1 2 3 4 5; do
  { ended=0; swift build --disable-keychain --jobs "${SELANCAR_JOBS:-4}" "$@" 2>&1 || ended=$?; echo "$ended" >"$said.end"; } | tee "$said"
  ended="$(cat "$said.end")"
  if [ "$ended" = 0 ] || ! grep -q "cache poisoned" "$said"; then exit "$ended"; fi
  # A real mistake in the code does not get better by going on.
  if grep -E "error:" "$said" | grep -vqE "cache poisoned|SwiftCompile .* failed|Build failed|SwiftDriver"; then exit "$ended"; fi
  echo "Another checkout compiled the same at the same moment. Going on."
done
exit "$ended"
