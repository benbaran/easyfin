#!/usr/bin/env bash

set -euo pipefail

ios_simulator="$1"
tvos_simulator="$2"
derived_data="$3"
ios_pid=""
tvos_pid=""

cleanup() {
    for pid in "$ios_pid" "$tvos_pid"; do
        if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
            kill "$pid" 2>/dev/null || true
            wait "$pid" 2>/dev/null || true
        fi
    done
}
trap cleanup EXIT

echo "==> Testing iOS and tvOS UI in parallel"
xcodebuild \
    -project EasyFin.xcodeproj \
    -scheme EasyFin \
    -configuration Debug \
    -destination "id=$ios_simulator" \
    -derivedDataPath "$derived_data/ios" \
    test \
    -only-testing:EasyFinUITests \
    CODE_SIGNING_ALLOWED=NO \
    COMPILER_INDEX_STORE_ENABLE=NO >"$derived_data/ios.log" 2>&1 &
ios_pid=$!

xcodebuild \
    -project EasyFin.xcodeproj \
    -scheme EasyFinTV \
    -configuration Debug \
    -destination "id=$tvos_simulator" \
    -derivedDataPath "$derived_data/tvos" \
    test \
    -only-testing:EasyFinTVUITests \
    CODE_SIGNING_ALLOWED=NO \
    COMPILER_INDEX_STORE_ENABLE=NO >"$derived_data/tvos.log" 2>&1 &
tvos_pid=$!

tvos_status=0
wait "$tvos_pid" || tvos_status=$?
tvos_pid=""
echo "==> tvOS UI test output"
cat "$derived_data/tvos.log"

ios_status=0
wait "$ios_pid" || ios_status=$?
ios_pid=""
echo "==> iOS UI test output"
cat "$derived_data/ios.log"

if [[ "$ios_status" != 0 || "$tvos_status" != 0 ]]; then
    echo "UI tests failed (iOS: $ios_status, tvOS: $tvos_status)." >&2
    exit 1
fi
