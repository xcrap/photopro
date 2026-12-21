#!/bin/bash
# Runs the SunCalc package tests and the app's unit tests, without the UI tests.
# SIMULATOR_ID chooses the simulator. Otherwise it is an iPhone with the newest iOS installed.
set -euo pipefail

cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

xcrun swift test --package-path SunCalc

simulator="${SIMULATOR_ID:-}"
if [[ -z "$simulator" ]]; then
    # simctl lists the runtimes from oldest to newest: "    iPhone 17 (UDID) (Shutdown)".
    simulator="$(xcrun simctl list devices available | sed -nE 's/^ +iPhone .*\(([0-9A-F-]{36})\) \(.*/\1/p' | tail -1)"
fi
if [[ -z "$simulator" ]]; then
    echo 'No iPhone simulator is installed. Add one in Xcode > Settings > Components.' >&2
    exit 1
fi

# xcodebuild fails with "Busy" when it launches the app on a simulator that is still starting.
xcrun simctl bootstatus "$simulator" -b
xcodebuild \
    -project PhotoPro/PhotoPro.xcodeproj \
    -scheme PhotoPro \
    -destination "platform=iOS Simulator,id=$simulator" \
    -only-testing:PhotoProTests test
