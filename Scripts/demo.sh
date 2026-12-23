#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

runtime="$(
    xcrun simctl list runtimes -j |
        jq -r '[.runtimes[] | select(
            .platform == "iOS" and
            .isAvailable and
            (.identifier | test("-iPhone[0-9]|-Vision") | not)
        )] | .[0].identifier'
)"
if [[ -z "$runtime" || "$runtime" == "null" ]]; then
    echo "An available iOS Simulator runtime is required." >&2
    exit 1
fi

device="$(
    xcrun simctl list devices -j |
        jq -r --arg runtime "$runtime" \
            '.devices[$runtime][]? | select(.name == "EasyFin Demo") | .udid' |
        head -1
)"
if [[ -z "$device" ]]; then
    device="$(
        xcrun simctl create \
            "EasyFin Demo" \
            "com.apple.CoreSimulator.SimDeviceType.iPhone-17" \
            "$runtime"
    )"
else
    xcrun simctl shutdown "$device" >/dev/null 2>&1 || true
fi

xcrun simctl erase "$device"
xcrun simctl boot "$device"

derived_data="$(mktemp -d "${TMPDIR:-/tmp}/easyfin-demo.XXXXXX")"
xcodebuild \
    -project EasyFin.xcodeproj \
    -scheme EasyFin \
    -configuration Debug \
    -destination "id=$device" \
    -derivedDataPath "$derived_data" \
    build \
    CODE_SIGNING_ALLOWED=NO \
    COMPILER_INDEX_STORE_ENABLE=NO

xcrun simctl install \
    "$device" \
    "$derived_data/Build/Products/Debug-iphonesimulator/EasyFin.app"
xcrun simctl launch "$device" io.github.benbaran.easyfin -demo-mode

open "/Applications/Xcode.app/Contents/Applications/DeviceHub.app"
echo "Cinewisp Demo is running on $device."
