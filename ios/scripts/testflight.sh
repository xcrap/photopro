#!/bin/bash
set -euo pipefail

ios_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ios_dir"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

# The build must be exactly the commit that gets tagged.
commit="$(git rev-parse HEAD)"
require_commit() {
    local changes
    changes="$(git status --porcelain)"
    if [[ -n "$changes" || "$(git rev-parse HEAD)" != "$commit" ]]; then
        echo "The working tree does not match commit $commit. Commit the changes and run this again." >&2
        echo "$changes" >&2
        exit 1
    fi
}
require_commit

# A local distribution identity avoids the cloud signing failure for this team.
# https://developer.apple.com/forums/thread/843700
if ! security find-identity -v -p codesigning | /usr/bin/grep -q 'Apple Distribution:.*(VQ5YW53SA9)'; then
    echo 'An Apple Distribution certificate for this team is required in the Mac keychain.' >&2
    exit 1
fi

xcrun swift scripts/CheckCometCoverage.swift
scripts/test.sh

mkdir -p build/TestFlight
release_dir="$(mktemp -d "$ios_dir/build/TestFlight/release.XXXXXX")"
echo "Release artifacts: $release_dir"

xcodebuild \
    -project PhotoPro/PhotoPro.xcodeproj \
    -scheme PhotoPro \
    -configuration Release \
    -destination 'generic/platform=iOS' \
    -archivePath "$release_dir/PhotoPro.xcarchive" \
    -allowProvisioningUpdates archive
# Nothing may have changed while the tests and the archive ran.
require_commit

xcodebuild \
    -exportArchive \
    -archivePath "$release_dir/PhotoPro.xcarchive" \
    -exportOptionsPlist scripts/TestFlightExportOptions.plist \
    -exportPath "$release_dir/export" \
    -allowProvisioningUpdates

echo 'Upload succeeded. Wait for Apple processing and confirm the build is available in TestFlight.'

# Xcode chooses the build number during the upload and records it in the archive.
info="$release_dir/PhotoPro.xcarchive/Info.plist"
if version="$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleShortVersionString' "$info")" &&
    build="$(/usr/libexec/PlistBuddy -c 'Print :Distributions:0:uploadedBuildNumber' "$info")" &&
    git tag "testflight/$version-$build" "$commit"; then
    echo "Tagged $commit as testflight/$version-$build in this clone. Push the tag to share it."
else
    echo "The upload is complete, but commit $commit was not tagged. Tag it by hand." >&2
fi
