#!/bin/zsh
# Builds JohnnyCastaway.saver from the SwiftPM JohnnySaver dylib.
# Output: dist.noindex/JohnnyCastaway.saver
# Usage: Scripts/build-saver.sh [--install]
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG=release
# One build for Apple silicon and one for Intel, joined below. Newer Swift
# versions build both in the same folder, so each result is copied aside.
PARTS=$(mktemp -d)
trap 'rm -rf "$PARTS"' EXIT
for arch in arm64 x86_64; do
    swift build -c $CONFIG --arch $arch --product JohnnySaver
    DYLIB="$(swift build -c $CONFIG --arch $arch --show-bin-path)/libJohnnySaver.dylib"
    [[ -f "$DYLIB" ]] || { echo "error: $DYLIB not found" >&2; exit 1; }
    cp "$DYLIB" "$PARTS/$arch"
done

SAVER=dist.noindex/JohnnyCastaway.saver
rm -rf "$SAVER" dist/JohnnyCastaway.saver  # dist/ is the old location
mkdir -p "$SAVER/Contents/MacOS" "$SAVER/Contents/Resources"

cp Sources/JohnnySaver/Info.plist "$SAVER/Contents/Info.plist"
cp Licenses.txt "$SAVER/Contents/Resources/"
# The island that plays until there are game files, the same as on iPhone.
cp -R ios/JohnnyCastaway/Sample "$SAVER/Contents/Resources/Sample"

# Version from the latest tag (v0.2.0 -> 0.2.0), used for both
# CFBundleShortVersionString and CFBundleVersion. Same derivation as
# build-app.sh; the checked-in plist's values are only placeholders.
VERSION=$({ git describe --tags --abbrev=0 2>/dev/null || true; } | sed 's/^v//')
VERSION=${VERSION:-0.0.0}
/usr/libexec/PlistBuddy \
    -c "Set :CFBundleShortVersionString $VERSION" \
    -c "Set :CFBundleVersion $VERSION" \
    "$SAVER/Contents/Info.plist"
lipo -create "$PARTS"/* -output "$SAVER/Contents/MacOS/JohnnyCastaway"

# The copied SwiftPM product is an MH_DYLIB, so it still has LC_ID_DYLIB.
# An empty install name is rejected by dyld on macOS 27 (issue #1).
install_name_tool -id "@rpath/JohnnyCastaway" "$SAVER/Contents/MacOS/JohnnyCastaway"
ID=$(otool -D "$SAVER/Contents/MacOS/JohnnyCastaway" | sed -n "2p")
[[ -n "$ID" ]] || { echo "error: empty LC_ID_DYLIB install name" >&2; exit 1; }

# Ad-hoc signature (arm64 requires a signature to load at all).
# Set CODESIGN_ID to a Developer ID for distribution.
codesign --force --deep --sign "${CODESIGN_ID:--}" "$SAVER"

echo "built $SAVER"

if [[ "${1:-}" == "--install" ]]; then
    DEST="$HOME/Library/Screen Savers"
    mkdir -p "$DEST"
    rm -rf "$DEST/JohnnyCastaway.saver"
    cp -R "$SAVER" "$DEST/"
    echo "installed to $DEST/JohnnyCastaway.saver"
    echo "If it was already selected, restart legacyScreenSaver:"
    echo "  killall -9 legacyScreenSaver 2>/dev/null || true"
fi
