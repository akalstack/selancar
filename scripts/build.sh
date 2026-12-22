#!/bin/sh
# Builds build/Selancar.app.
#   scripts/build.sh            release, Apple silicon and Intel
#   scripts/build.sh --debug    debug, this Mac only
# Everything is written inside the project folder.
set -eu
cd "$(dirname "$0")/.."

app=build/Selancar.app
if [ "${1:-}" = "--debug" ]; then
  swift build --product Selancar
  binary="$(swift build --show-bin-path)/Selancar"
else
  # One architecture at a time, then joined. This needs less memory than building both at once.
  for arch in arm64 x86_64; do
    swift build -c release --product Selancar --arch "$arch" --scratch-path ".build/release-$arch"
  done
  binary=.build/Selancar-universal
  lipo -create -output "$binary" \
    "$(swift build -c release --arch arm64 --scratch-path .build/release-arm64 --show-bin-path)/Selancar" \
    "$(swift build -c release --arch x86_64 --scratch-path .build/release-x86_64 --show-bin-path)/Selancar"
fi

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/Selancar"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/Selancar.icns "$app/Contents/Resources/Selancar.icns"
# Signed for this Mac only. Signing for distribution belongs to Stage 3.
codesign --force --sign - "$app"
echo "Built $app ($(lipo -archs "$app/Contents/MacOS/Selancar"))"
