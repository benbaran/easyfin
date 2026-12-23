#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

mode="${1:-all}"
if [[ $# -gt 1 ]] || [[ "$mode" != all && "$mode" != core && "$mode" != ios &&
    "$mode" != ios-long && "$mode" != ios-rest && "$mode" != tvos ]]; then
    echo "Usage: $0 [all|core|ios|ios-long|ios-rest|tvos]" >&2
    exit 1
fi

if [[ "$mode" == all || "$mode" == core ]]; then
    command -v swift >/dev/null || {
        echo "Swift is required to run validation." >&2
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

    echo "==> Testing the UI test runner"
    bash "$repo_root/Scripts/test-ui-test-runner.sh"

    echo "==> Testing privacy manifest validation"
    bash "$repo_root/Scripts/test-privacy-manifests.sh"

    echo "==> Testing required validation results"
    bash "$repo_root/Scripts/test-validation-results.sh"

    echo "==> Testing documentation change classification"
    bash "$repo_root/Scripts/test-docs-only-changes.sh"

    echo "==> Testing local validation reuse"
    bash "$repo_root/Scripts/test-local-validation.sh"

    echo "==> Testing release archive validation"
    bash "$repo_root/Scripts/test-release-archives.sh"
fi

if [[ "$mode" == core ]]; then
    echo "EasyFin core validation checks passed."
    exit 0
fi

command -v xcodebuild >/dev/null || {
    echo "Xcode is required to run validation." >&2
    exit 1
}

derived_data="$(mktemp -d "${TMPDIR:-/tmp}/easyfin-validation.XXXXXX")"
trap 'rm -rf "$derived_data"' EXIT

simulator=""
if [[ "$mode" == all || "$mode" == ios* ]]; then
    simulator="$(
        xcrun simctl list devices available -j |
            jq -r --arg runtime "${EASYFIN_IOS_SIMULATOR_RUNTIME:-}" '
                [.devices | to_entries[] |
                select($runtime == "" or .key == $runtime) | .value[] | select(
                    .isAvailable and
                    ((.name == "EasyFin Demo") or (.name | startswith("iPhone")))
                )] |
                sort_by(.name != "EasyFin Demo") |
                .[0].udid
            '
    )"
    if [[ -z "$simulator" || "$simulator" == "null" ]]; then
        echo "No iPhone simulator is available for UI tests${EASYFIN_IOS_SIMULATOR_RUNTIME:+ with runtime $EASYFIN_IOS_SIMULATOR_RUNTIME}." >&2
        exit 1
    fi
    echo "==> Using iPhone simulator: $simulator"
    if [[ "${EASYFIN_IOS_WAIT_FOR_BOOT:-0}" == 1 ]]; then
        echo "==> Waiting for iPhone simulator to finish booting"
        if ! xcrun simctl bootstatus "$simulator" -b; then
            echo "iPhone simulator failed to boot; UI tests were not run." >&2
            exit 1
        fi
    fi
fi

tvos_simulator=""
if [[ "$mode" == all || "$mode" == tvos ]]; then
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
fi

bash "$repo_root/Scripts/run-ui-tests.sh" "$simulator" "$tvos_simulator" "$derived_data" "$mode"

echo "==> Checking bundled privacy manifests"
privacy_mode="$mode"
if [[ "$mode" == ios-* ]]; then
    privacy_mode=ios
fi
bash "$repo_root/Scripts/check-privacy-manifests.sh" "$derived_data" "$privacy_mode"

if [[ "$mode" == all ]]; then
    bash "$repo_root/Scripts/validate-release.sh"
    echo "All EasyFin validation checks passed."
else
    echo "EasyFin $mode validation checks passed."
fi
