#!/bin/zsh
# Builds Johnny Castaway.app from the SwiftPM JohnnyDemo executable.
# Output: dist.noindex/Johnny Castaway.app
# Usage: Scripts/build-app.sh [--install]   (--install copies to /Applications)
set -euo pipefail
cd "$(dirname "$0")/.."

# One build for Apple silicon and one for Intel, joined below. Newer Swift
# versions build both in the same folder, so each result is copied aside.
PARTS=$(mktemp -d)
trap 'rm -rf "$PARTS"' EXIT
for arch in arm64 x86_64; do
    swift build -c release --arch $arch --product JohnnyDemo
    cp "$(swift build -c release --arch $arch --show-bin-path)/JohnnyDemo" "$PARTS/$arch"
done

# The .noindex suffix keeps Spotlight from listing this build as a second
# Johnny Castaway next to the installed app. Builds used to go to dist/, so
# a copy left there is removed too.
APP="dist.noindex/Johnny Castaway.app"
rm -rf "$APP" "dist/Johnny Castaway.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

lipo -create "$PARTS"/* -output "$APP/Contents/MacOS/Johnny Castaway"
swift Scripts/make-icon.swift "$APP/Contents/Resources/AppIcon.icns"
cp Licenses.txt "$APP/Contents/Resources/"
# The island that plays until there are game files, the same as on iPhone.
cp -R ios/JohnnyCastaway/Sample "$APP/Contents/Resources/Sample"

# Version from the latest tag (v0.2.0 -> 0.2.0). CFBundleVersion is set to the
# same string so the About panel shows just "Version 0.2.0", no "(build)".
VERSION=$({ git describe --tags --abbrev=0 2>/dev/null || true; } | sed 's/^v//')
VERSION=${VERSION:-0.0.0}

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Johnny Castaway</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>net.cyduck.JohnnyCastaway.app</string>
    <key>CFBundleName</key>
    <string>Johnny Castaway</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$VERSION</string>
    <key>LSMinimumSystemVersion</key>
    <string>12.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>MIT license. Not affiliated with Sierra/Dynamix.</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign "${CODESIGN_ID:--}" "$APP"
echo "built $APP"

if [[ "${1:-}" == "--install" ]]; then
    rm -rf "/Applications/Johnny Castaway.app"
    cp -R "$APP" /Applications/
    echo "installed to /Applications/Johnny Castaway.app"
fi
