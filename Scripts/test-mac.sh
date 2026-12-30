#!/usr/bin/env bash
# Builds and tests the Mac app. Its tests move the pointer and type, so leave the Mac alone while they run.

set -euo pipefail

action="${1:-test}"
if [[ $# -gt 1 ]] || [[ "$action" != test && "$action" != build-for-testing && "$action" != test-without-building ]]; then
    echo "Usage: $0 [test|build-for-testing|test-without-building]" >&2
    exit 1
fi
cd "$(dirname "${BASH_SOURCE[0]}")/.."
derived_data="${CINEWISP_UI_DERIVED_DATA:-${CINEWISP_LOCAL_DERIVED_DATA:-$PWD/.build/ui-validation}}/mac"

result_args=()
if [[ -n "${CINEWISP_UI_TEST_RESULTS_DIR:-}" && "$action" != build-for-testing ]]; then
    mkdir -p "$CINEWISP_UI_TEST_RESULTS_DIR"
    result_args=(-resultBundlePath "$CINEWISP_UI_TEST_RESULTS_DIR/mac.xcresult" -collect-test-diagnostics never)
fi
# Signed only for this computer. Without a team, macOS wouldn't open an app that shares a keychain.
xcodebuild "$action" \
    -project Cinewisp.xcodeproj \
    -scheme CinewispMac \
    -configuration Debug \
    -destination "platform=macOS,arch=$(uname -m)" \
    -derivedDataPath "$derived_data" \
    ${result_args[@]+"${result_args[@]}"} \
    CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= CODE_SIGN_ENTITLEMENTS= \
    COMPILER_INDEX_STORE_ENABLE=NO
bash Scripts/check-declared-apis.sh Cinewisp/PrivacyInfo.xcprivacy macos Cinewisp CinewispMac Sources
manifest="$derived_data/Build/Products/Debug/Cinewisp.app/Contents/Resources/PrivacyInfo.xcprivacy"
if ! cmp -s <(plutil -convert json -o - Cinewisp/PrivacyInfo.xcprivacy) <(plutil -convert json -o - "$manifest"); then
    echo "The Mac app's privacy manifest is missing or differs from its source: $manifest" >&2
    exit 1
fi
