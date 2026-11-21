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

echo "==> Building tvOS"
xcodebuild \
    -project EasyFin.xcodeproj \
    -scheme EasyFinTV \
    -configuration Debug \
    -destination "generic/platform=tvOS Simulator" \
    -derivedDataPath "$derived_data/tvos" \
    build \
    CODE_SIGNING_ALLOWED=NO \
    COMPILER_INDEX_STORE_ENABLE=NO

echo "All EasyFin validation checks passed."
