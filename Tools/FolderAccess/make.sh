#!/bin/sh
# Builds "build/Folder Access.app", see main.swift.
#   scripts/with-signature.sh sh Tools/FolderAccess/make.sh   signs it like Selancar, so macOS remembers a yes the same way
set -eu
cd "$(dirname "$0")/../.."
app="build/Folder Access.app"
mkdir -p "$app/Contents/MacOS"
xcrun swiftc -O -o "$app/Contents/MacOS/FolderAccess" Tools/FolderAccess/main.swift
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.akalstack.folder-access</string>
<key>CFBundleExecutable</key><string>FolderAccess</string>
<key>CFBundleName</key><string>Folder Access</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>
P
scripts/sign.sh "$app"
echo "Built $app"
