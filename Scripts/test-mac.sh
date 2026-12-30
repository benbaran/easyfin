#!/usr/bin/env bash
# Builds and tests the Mac app. "test-app" tests the code that all apps share, without showing anything.
# "test-ui" moves the pointer and types, so leave the Mac alone while it runs.

set -euo pipefail

action="${1:-test}"
selection=()
results=mac
case "$action" in
    test | build-for-testing) ;;
    test-app)
        action=test-without-building
        selection=(-only-testing:CinewispMacTests)
        results=mac-app
        ;;
    test-ui)
        action=test-without-building
        selection=(-only-testing:CinewispMacUITests)
        ;;
    *) action="" ;;
esac
if [[ $# -gt 1 || -z "$action" ]]; then
    echo "Usage: $0 [test|build-for-testing|test-app|test-ui]" >&2
    exit 1
fi
cd "$(dirname "${BASH_SOURCE[0]}")/.."
derived_data="${CINEWISP_UI_DERIVED_DATA:-${CINEWISP_LOCAL_DERIVED_DATA:-$PWD/.build/ui-validation}}/mac"

result_args=()
if [[ -n "${CINEWISP_UI_TEST_RESULTS_DIR:-}" && "$action" != build-for-testing ]]; then
    mkdir -p "$CINEWISP_UI_TEST_RESULTS_DIR"
    result_args=(-resultBundlePath "$CINEWISP_UI_TEST_RESULTS_DIR/$results.xcresult" -collect-test-diagnostics never)
fi
# One test that hangs ends by itself, and the others still run.
time_limits=()
if [[ "$action" != build-for-testing ]]; then
    time_limits=(-test-timeouts-enabled YES -default-test-execution-time-allowance 300 -maximum-test-execution-time-allowance 300)
fi
# The tests see a variable with this prefix, without it.
if [[ -n "${CINEWISP_PHOTOGRAPHS:-}" ]]; then
    export TEST_RUNNER_CINEWISP_PHOTOGRAPHS="$CINEWISP_PHOTOGRAPHS"
fi
# Signed only for this computer. Without a team, macOS wouldn't open an app that shares a keychain.
xcodebuild "$action" \
    -project Cinewisp.xcodeproj \
    -scheme CinewispMac \
    -configuration Debug \
    -destination "platform=macOS,arch=$(uname -m)" \
    -derivedDataPath "$derived_data" \
    -enableCodeCoverage YES \
    ${selection[@]+"${selection[@]}"} \
    ${time_limits[@]+"${time_limits[@]}"} \
    ${result_args[@]+"${result_args[@]}"} \
    CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= CODE_SIGN_ENTITLEMENTS= \
    COMPILER_INDEX_STORE_ENABLE=NO
if [[ "$results" == mac-app && "${#result_args[@]}" -gt 0 ]]; then
    bash Scripts/report-app-coverage.sh "$CINEWISP_UI_TEST_RESULTS_DIR/$results.xcresult"
fi
bash Scripts/check-declared-apis.sh Mac/PrivacyInfo.xcprivacy macos Mac Shared Sources
manifest="$derived_data/Build/Products/Debug/Cinewisp.app/Contents/Resources/PrivacyInfo.xcprivacy"
if ! cmp -s <(plutil -convert json -o - Mac/PrivacyInfo.xcprivacy) <(plutil -convert json -o - "$manifest"); then
    echo "The Mac app's privacy manifest is missing or differs from its source: $manifest" >&2
    exit 1
fi
