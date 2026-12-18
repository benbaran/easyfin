#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

derived_data="$(mktemp -d "${TMPDIR:-/tmp}/easyfin-validation.XXXXXX")"
trap 'rm -rf "$derived_data"' EXIT

command -v swift >/dev/null || {
    echo "Swift is required to run validation." >&2
    exit 1
}

command -v xcodebuild >/dev/null || {
    echo "Xcode is required to run validation." >&2
    exit 1
}

echo "==> Checking patch whitespace"
git diff --check

command -v swiftlint >/dev/null || {
    echo "SwiftLint is required. Run 'brew bundle' to install development tools." >&2
    exit 1
}

echo "==> Linting Swift"
swiftlint lint --strict

echo "==> Checking App Transport Security settings"
for plist in EasyFin/Info-iOS.plist EasyFin/Info-tvOS.plist; do
    if [[ "$(
        /usr/libexec/PlistBuddy -c \
            "Print :NSAppTransportSecurity:NSAllowsLocalNetworking" \
            "$plist" 2>/dev/null
    )" != "true" ]]; then
        echo "$plist must allow local-network HTTP with NSAllowsLocalNetworking." >&2
        exit 1
    fi
    if /usr/libexec/PlistBuddy -c \
        "Print :NSAppTransportSecurity:NSAllowsArbitraryLoads" \
        "$plist" >/dev/null 2>&1; then
        echo "$plist must not allow arbitrary cleartext HTTP loads." >&2
        exit 1
    fi
done

echo "==> Testing EasyFinCore with coverage"
swift test --enable-code-coverage
"$repo_root/Scripts/check-coverage.sh"

echo "==> Testing iOS UI"
simulator="$(
    xcrun simctl list devices available -j |
        jq -r '
            [.devices[][] | select(
                .isAvailable and
                ((.name == "EasyFin Demo") or (.name | startswith("iPhone")))
            )] |
            sort_by(.name != "EasyFin Demo") |
            .[0].udid
        '
)"
if [[ -z "$simulator" || "$simulator" == "null" ]]; then
    echo "No iPhone simulator is available for UI tests." >&2
    exit 1
fi

xcodebuild \
    -project EasyFin.xcodeproj \
    -scheme EasyFin \
    -configuration Debug \
    -destination "id=$simulator" \
    -derivedDataPath "$derived_data/ios" \
    test \
    -only-testing:EasyFinUITests \
    CODE_SIGNING_ALLOWED=NO \
    COMPILER_INDEX_STORE_ENABLE=NO

echo "==> Testing tvOS UI"
tvos_simulator="$(
    xcrun simctl list devices available -j |
        jq -r '
            [.devices[][] | select(
                .isAvailable and (.name | startswith("Apple TV"))
            )] |
            sort_by(.name) |
            .[0].udid
        '
)"
if [[ -z "$tvos_simulator" || "$tvos_simulator" == "null" ]]; then
    echo "No Apple TV simulator is available for UI tests." >&2
    exit 1
fi

xcodebuild \
    -project EasyFin.xcodeproj \
    -scheme EasyFinTV \
    -configuration Debug \
    -destination "id=$tvos_simulator" \
    -derivedDataPath "$derived_data/tvos" \
    test \
    -only-testing:EasyFinTVUITests \
    CODE_SIGNING_ALLOWED=NO \
    COMPILER_INDEX_STORE_ENABLE=NO

echo "All EasyFin validation checks passed."
