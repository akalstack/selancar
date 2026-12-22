#!/bin/sh
# Builds build/Selancar.app.
#   scripts/build.sh            release, Apple silicon and Intel
#   scripts/build.sh --debug    debug, this Mac only
# Everything is written inside the project folder.
set -eu
cd "$(dirname "$0")/.."

scripts/core.sh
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
# The icon, straight from the logo files. Assets.car is for macOS 26 and later, the .icns for older.
cp design/logo/final/Assets.car design/logo/final/Selancar.icns "$app/Contents/Resources/"
# The font of the greeting, with its license beside it.
cp -R Resources/Fonts "$app/Contents/Resources/"
# The marks of the AI services, with their note.
cp -R Resources/Providers "$app/Contents/Resources/"
# Signed for this Mac only. Signing for distribution belongs to Stage 3.
codesign --force --sign - "$app"
echo "Built $app ($(lipo -archs "$app/Contents/MacOS/Selancar"))"
