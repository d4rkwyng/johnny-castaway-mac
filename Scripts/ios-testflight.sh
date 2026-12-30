#!/bin/zsh
# Builds the iPhone and iPad app and sends it to TestFlight.
#
#   Scripts/ios-testflight.sh archive [output dir]
#       Makes an unsigned archive. Needs no Apple account. Its version is the
#       latest tag's, as on the Mac. Set VERSION where there are no tags, or
#       before the release is tagged.
#   Scripts/ios-testflight.sh upload <Castaway.xcarchive>
#       Signs the archive with Apple's cloud signing and uploads it. Needs an
#       App Store Connect API key with the Admin role:
#         ASC_KEY_PATH    the AuthKey_<key id>.p8 file
#         ASC_ISSUER_ID   the issuer ID shown above the keys in App Store Connect
#         ASC_KEY_ID      only if the file has another name
#   Scripts/ios-testflight.sh sign <Castaway.xcarchive>
#       Like upload, but leaves the signed app in a "signed" folder next to the
#       archive and sends nothing to TestFlight.
#
# Builds can only go to internal testers. Set EXTERNAL=1 to lift that.
set -euo pipefail
SELF=${0:A}
# Relative paths mean the folder this was started from.
TARGET=${2:+${2:A}}
[[ -n ${ASC_KEY_PATH:-} ]] && ASC_KEY_PATH=${ASC_KEY_PATH:A}
cd "${SELF:h:h}"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}

case ${1:-} in
archive)
    OUT=${TARGET:-$PWD/dist.noindex/ios}
    mkdir -p "$OUT"
    # Every upload needs a higher build number; the commit count only goes up.
    if [[ $(git rev-parse --is-shallow-repository) == true ]]; then
        echo "error: this is a shallow clone, so the build number would be wrong" >&2
        exit 1
    fi
    BUILD=${BUILD:-$(git rev-list --count HEAD)}
    # The version comes from the latest tag, as in build-app.sh, so the iPhone,
    # iPad and Mac apps always have the same one.
    VERSION=${VERSION:-$({ git describe --tags --abbrev=0 2>/dev/null || true; } | sed 's/^v//')}
    if [[ -z $VERSION ]]; then
        echo "error: no tag to take the version from; fetch the tags, or set VERSION" >&2
        exit 1
    fi
    rm -rf "$OUT/Castaway.xcarchive"
    xcodebuild archive -project ios/JohnnyCastaway.xcodeproj -scheme JohnnyCastaway \
        -destination "generic/platform=iOS" -archivePath "$OUT/Castaway.xcarchive" \
        -derivedDataPath "$OUT/dd" CODE_SIGNING_ALLOWED=NO \
        CURRENT_PROJECT_VERSION="$BUILD" MARKETING_VERSION="$VERSION" -quiet
    echo "$OUT/Castaway.xcarchive (version $VERSION, build $BUILD)"
    ;;
upload|sign)
    ARCHIVE=${TARGET:?give the .xcarchive}
    : ${ASC_KEY_PATH:?set it to the AuthKey_<key id>.p8 file} ${ASC_ISSUER_ID:?set it to the issuer ID}
    KEY_ID=${ASC_KEY_ID:-${${ASC_KEY_PATH:t:r}#AuthKey_}}
    TMP=$(mktemp -d)
    trap 'rm -rf "$TMP"' EXIT
    DEST=upload OUT=$TMP/export
    [[ $1 == sign ]] && DEST=export OUT=${ARCHIVE:h}/signed
    INTERNAL=true
    [[ ${EXTERNAL:-} == 1 ]] && INTERNAL=false
    cat > "$TMP/options.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key><string>app-store-connect</string>
	<key>destination</key><string>$DEST</string>
	<key>teamID</key><string>V868MD2SHX</string>
	<key>signingStyle</key><string>automatic</string>
	<key>manageAppVersionAndBuildNumber</key><false/>
	<key>testFlightInternalTestingOnly</key><$INTERNAL/>
</dict>
</plist>
PLIST
    xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUT" \
        -exportOptionsPlist "$TMP/options.plist" -allowProvisioningUpdates \
        -authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$KEY_ID" \
        -authenticationKeyIssuerID "$ASC_ISSUER_ID"
    ;;
*)
    sed -n '2,20p' "$SELF"
    exit 2
    ;;
esac
