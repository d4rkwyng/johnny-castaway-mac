#!/bin/zsh
# Builds the iOS app and runs its UI tests on one simulator.
# Usage: Scripts/ios-ui-tests.sh <simulator name or UDID> [folder with RESOURCE.MAP/RESOURCE.001] [output dir]
# Without the folder only the welcome-screen tests run. The files, and
# johnnycastaway.exe if the folder has it, are copied
# into the simulator's "On My iPhone/iPad" storage, never into the repo.
# ONLY=testName runs a single test.
set -euo pipefail
cd "$(dirname "$0")/.."
DEVICE=$1; ASSETS=${2:-}; OUT=${3:-$PWD/.dd/ios-ui}
mkdir -p "$OUT"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}

UDID=$(xcrun simctl list devices available | grep -F "$DEVICE (" | grep -oE '[0-9A-F-]{36}' | head -1 || true)
UDID=${UDID:-$DEVICE}
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" >/dev/null

if [[ -n $ASSETS ]]; then
    ASSETS=$(cd "$ASSETS" && pwd)
    export TEST_RUNNER_JC_ASSET_DIR=$ASSETS
    # The Files app's local storage only exists once Files has run, and a
    # simulator that has just started can refuse to open it.
    for _ in {1..60}; do
        xcrun simctl launch "$UDID" com.apple.DocumentsApp >/dev/null 2>&1 || true
        GROUP=$(xcrun simctl get_app_container "$UDID" com.apple.DocumentsApp groups 2>/dev/null \
            | awk '$1 == "group.com.apple.FileProvider.LocalStorage" {print $2}' || true)
        [[ -n $GROUP ]] && break
        sleep 2
    done
    if [[ -n $GROUP ]]; then
        mkdir -p "$GROUP/File Provider Storage/JohnnyTest"
        cp "$ASSETS"/RESOURCE.{MAP,001} "$GROUP/File Provider Storage/JohnnyTest/"
        rm -f "$GROUP/File Provider Storage/JohnnyTest/johnny.zip"
        zip -qj "$GROUP/File Provider Storage/JohnnyTest/johnny.zip" "$ASSETS"/RESOURCE.{MAP,001}
        rm -f "$GROUP/File Provider Storage/JohnnyTest/Setup.exe"
        if [[ -f $ASSETS/johnnycastaway.exe ]]; then
            cp "$ASSETS/johnnycastaway.exe" "$GROUP/File Provider Storage/JohnnyTest/Setup.exe"
        fi
        echo "not a game file" > "$GROUP/File Provider Storage/JohnnyTest/holiday.txt"
        export TEST_RUNNER_JC_PICKER_FILES=1
    else
        echo "error: no Files storage found, so the picker tests can't run" >&2
        exit 1
    fi
    xcrun simctl terminate "$UDID" com.apple.DocumentsApp >/dev/null 2>&1 || true
fi

rm -rf "$OUT/result.xcresult" "$OUT/shots"
RC=0
xcodebuild test -project ios/JohnnyCastaway.xcodeproj -scheme JohnnyCastaway \
    -destination "id=$UDID" -derivedDataPath "$OUT/dd" -resultBundlePath "$OUT/result.xcresult" \
    ${ONLY:+-only-testing:JohnnyUITests/JohnnyUITests/$ONLY} -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO > "$OUT/xcodebuild.log" 2>&1 || RC=$?
grep -E "error:|warning: .*swift|Test Case.*(passed|failed|skipped)|\*\* " "$OUT/xcodebuild.log" | sort -u || true
[[ -d $OUT/result.xcresult ]] && xcrun xcresulttool export attachments \
    --path "$OUT/result.xcresult" --output-path "$OUT/shots" >/dev/null || true
exit $RC
