#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

mode="${1:-all}"
phase="${2:-all}"
phase_started=$SECONDS
if [[ $# -gt 2 ]] || [[ "$mode" != all && "$mode" != core && "$mode" != ios &&
    "$mode" != ios-1 && "$mode" != ios-2 && "$mode" != ios-3 && "$mode" != ios-rest && "$mode" != ipad && "$mode" != tvos ]] ||
    [[ "$phase" != all && "$phase" != build && "$phase" != prepare && "$phase" != test && "$phase" != privacy ]] ||
    [[ "$phase" != all && ("$mode" == all || "$mode" == core) ]]; then
    echo "Usage: $0 [all|core|ios|ios-1|ios-2|ios-3|ios-rest|ipad|tvos] [build|prepare|test|privacy]" >&2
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
    for plist in iOS/Info.plist tvOS/Info.plist Mac/Info.plist; do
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

    echo "==> Checking what the Mac app may do"
    # Without these, macOS silently keeps the app from finding a library and hearing back from it.
    for permission in app-sandbox network.client network.server; do
        if [[ "$(
            /usr/libexec/PlistBuddy -c "Print :com.apple.security.$permission" \
                Mac/App.entitlements 2>/dev/null
        )" != "true" ]]; then
            echo "Mac/App.entitlements must allow com.apple.security.$permission." >&2
            exit 1
        fi
    done

    echo "==> Testing CinewispCore with coverage"
    swift test --enable-code-coverage
    "$repo_root/Scripts/check-coverage.sh"

    echo "==> Testing the UI test runner"
    bash "$repo_root/Scripts/test-ui-test-runner.sh"

    echo "==> Testing privacy manifest validation"
    bash "$repo_root/Scripts/test-privacy-manifests.sh"

    echo "==> Testing required validation results"
    bash "$repo_root/Scripts/test-validation-results.sh"

    echo "==> Testing app coverage reporting"
    bash "$repo_root/Scripts/test-app-coverage.sh"

    echo "==> Testing nightly result reporting"
    bash "$repo_root/Scripts/test-report-nightly.sh"
    bash "$repo_root/Scripts/test-publish-badges.sh"
    bash "$repo_root/Scripts/test-publish-release.sh"
    bash "$repo_root/Scripts/test-signed-app.sh"

    echo "==> Testing documentation change classification"
    bash "$repo_root/Scripts/test-docs-only-changes.sh"

    echo "==> Testing main-branch protection"
    bash "$repo_root/Scripts/test-pre-push-hook.sh"

    echo "==> Testing release archive validation"
    bash "$repo_root/Scripts/test-release-configuration.sh"
    bash "$repo_root/Scripts/test-release-archives.sh"
fi

if [[ "$mode" == core ]]; then
    echo "Cinewisp core validation checks passed."
    exit 0
fi

command -v xcodebuild >/dev/null || {
    echo "Xcode is required to run validation." >&2
    exit 1
}

if [[ "$phase" == all ]]; then
    # Keep build output between local runs so only changed code is rebuilt.
    derived_data="${CINEWISP_LOCAL_DERIVED_DATA:-$repo_root/.build/ui-validation}"
    mkdir -p "$derived_data"
else
    if [[ -z "${CINEWISP_UI_DERIVED_DATA:-}" ]]; then
        echo "CINEWISP_UI_DERIVED_DATA is required to share build output between validation phases." >&2
        exit 1
    fi
    derived_data="$CINEWISP_UI_DERIVED_DATA"
    mkdir -p "$derived_data"
fi
finish_validation() {
    local status=$?
    local result=passed
    [[ "$status" == 0 ]] || result=failed
    if [[ "$phase" != all ]]; then
        echo "==> $mode / $phase $result in $((SECONDS - phase_started)) seconds"
        if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
            printf '### %s / %s\n\n- Result: %s\n- Duration: %s seconds\n\n' \
                "$mode" "$phase" "$result" "$((SECONDS - phase_started))" >>"$GITHUB_STEP_SUMMARY"
        fi
    fi
}
trap finish_validation EXIT

# The startup logo makes a small picture, up to about 60 KB with Apple TV's progress bar. Home screens make 110 KB or more.
shows_home_screen() {
    local picture="$derived_data/simulator-screen.jpg"
    local wait="${CINEWISP_SCREEN_CHECK_INTERVAL:-2}"
    local size=0
    # GitHub's machines can take over a minute, and starting again would lose that progress.
    for _ in {1..45}; do
        if xcrun simctl io "$1" screenshot --type=jpeg "$picture" >/dev/null 2>&1; then
            size="$(wc -c <"$picture" | tr -d ' ')"
            if [[ "$size" -gt 85000 ]]; then
                echo "==> The home screen is showing ($size bytes)"
                return 0
            fi
        fi
        sleep "$wait"
    done
    echo "==> The last picture of the screen was $size bytes"
    if [[ -n "${CINEWISP_UI_TEST_RESULTS_DIR:-}" && -f "$picture" ]]; then
        mkdir -p "$CINEWISP_UI_TEST_RESULTS_DIR"
        cp "$picture" "$CINEWISP_UI_TEST_RESULTS_DIR/"
    fi
    return 1
}

# New simulators sometimes report that they started while their screen still shows the startup logo.
# Tests that look at pictures of the screen then fail, so start the simulator again.
boot_simulator() {
    local device_id="$1"
    for _ in {1..3}; do
        xcrun simctl bootstatus "$device_id" -b || return 1
        # Only fresh GitHub simulators are restarted, never one that a developer is using.
        [[ "$phase" == prepare ]] || return 0
        shows_home_screen "$device_id" && return 0
        echo "==> The simulator is stuck on its startup screen; starting it again"
        xcrun simctl shutdown "$device_id" || return 1
    done
    echo "The simulator never showed its home screen." >&2
    return 1
}

simulator=""
tvos_simulator=""
if [[ "$phase" == prepare ]]; then
    rm -f "$derived_data/.cinewisp-ui-state"
fi
if [[ "$phase" == test || "$phase" == privacy ]]; then
    if [[ ! -f "$derived_data/.cinewisp-ui-build" ]] ||
        [[ "$(cat "$derived_data/.cinewisp-ui-build")" != "$mode" ]]; then
        echo "Building $mode must succeed before running $phase." >&2
        exit 1
    fi
    if [[ ! -f "$derived_data/.cinewisp-ui-state" ]]; then
        echo "Simulator preparation must succeed before running $phase." >&2
        exit 1
    fi
    if ! {
        IFS= read -r prepared_mode &&
            IFS= read -r simulator &&
            IFS= read -r tvos_simulator
    } <"$derived_data/.cinewisp-ui-state"; then
        echo "The saved simulator preparation is incomplete; rerun the prepare phase." >&2
        exit 1
    fi
    if [[ "$prepared_mode" != "$mode" ]] ||
        [[ ("$mode" == ios* || "$mode" == ipad) && -z "$simulator" ]] ||
        [[ "$mode" == tvos && -z "$tvos_simulator" ]]; then
        echo "The saved simulator preparation does not match $mode; rerun the prepare phase." >&2
        exit 1
    fi
fi
if [[ ("$phase" == all || "$phase" == prepare) && ("$mode" == all || "$mode" == ios* || "$mode" == ipad) ]]; then
    device=iPhone
    [[ "$mode" == ipad ]] && device=iPad
    simulator="$(
        xcrun simctl list devices available -j |
            jq -r --arg runtime "${CINEWISP_IOS_SIMULATOR_RUNTIME:-}" --arg device "$device" '
                [.devices | to_entries[] |
                select($runtime == "" or .key == $runtime) | .value[] | select(
                    .isAvailable and
                    (($device == "iPhone" and .name == "Cinewisp Demo") or (.name | startswith($device)))
                )] |
                sort_by(.name != "Cinewisp Demo") |
                .[0].udid
            '
    )"
    if [[ -z "$simulator" || "$simulator" == "null" ]]; then
        echo "No $device simulator is available for UI tests${CINEWISP_IOS_SIMULATOR_RUNTIME:+ with runtime $CINEWISP_IOS_SIMULATOR_RUNTIME}." >&2
        exit 1
    fi
    echo "==> Using $device simulator: $simulator"
    # A simulator booted here stays running, so later runs skip its slow startup.
    if [[ "$phase" == all || "$phase" == prepare ]]; then
        echo "==> Waiting for $device simulator to finish booting"
        if ! boot_simulator "$simulator"; then
            echo "$device simulator failed to boot; UI tests were not run." >&2
            exit 1
        fi
    fi
fi

if [[ ("$phase" == all || "$phase" == prepare) && ("$mode" == all || "$mode" == tvos) ]]; then
    tvos_simulator="$(
        xcrun simctl list devices available -j |
            jq -r --arg runtime "${CINEWISP_TVOS_SIMULATOR_RUNTIME:-}" '
                [.devices | to_entries[] |
                select($runtime == "" or .key == $runtime) | .value[] | select(
                    .isAvailable and (.name | startswith("Apple TV"))
                )] |
                sort_by(.name) |
                .[0].udid
            '
    )"
    if [[ -z "$tvos_simulator" || "$tvos_simulator" == "null" ]]; then
        echo "No Apple TV simulator is available for UI tests${CINEWISP_TVOS_SIMULATOR_RUNTIME:+ with runtime $CINEWISP_TVOS_SIMULATOR_RUNTIME}." >&2
        exit 1
    fi
    if [[ "$phase" == all || "$phase" == prepare ]]; then
        echo "==> Waiting for Apple TV simulator to finish booting"
        if ! boot_simulator "$tvos_simulator"; then
            echo "Apple TV simulator failed to boot; UI tests were not run." >&2
            exit 1
        fi
    fi
fi

if [[ "$phase" == prepare ]]; then
    printf '%s\n' "$mode" "$simulator" "$tvos_simulator" >"$derived_data/.cinewisp-ui-state"
    exit 0
elif [[ "$phase" == build ]]; then
    # Builds before any simulator starts: Xcode can stall for minutes while a new simulator settles.
    rm -f "$derived_data/.cinewisp-ui-build"
    bash "$repo_root/Scripts/run-ui-tests.sh" "" "" "$derived_data" "$mode" build-for-testing
    echo "$mode" >"$derived_data/.cinewisp-ui-build"
    exit 0
elif [[ "$phase" == test ]]; then
    bash "$repo_root/Scripts/run-ui-tests.sh" "$simulator" "$tvos_simulator" "$derived_data" "$mode" test-without-building
    exit 0
elif [[ "$phase" == all ]]; then
    bash "$repo_root/Scripts/run-ui-tests.sh" "$simulator" "$tvos_simulator" "$derived_data" "$mode"
fi

echo "==> Checking bundled privacy manifests"
privacy_mode="$mode"
if [[ "$mode" == ios-* || "$mode" == ipad ]]; then
    privacy_mode=ios
fi
bash "$repo_root/Scripts/check-privacy-manifests.sh" "$derived_data" "$privacy_mode"

if [[ "$mode" == all ]]; then
    # Only built here. Its tests would take over the pointer and the keyboard.
    bash "$repo_root/Scripts/test-mac.sh" build-for-testing
    bash "$repo_root/Scripts/validate-release.sh"
    echo "All Cinewisp validation checks passed."
else
    echo "Cinewisp $mode validation checks passed."
fi
