#!/usr/bin/env bash

set -euo pipefail

ios_simulator="$1"
tvos_simulator="$2"
derived_data="$3"
mode="${4:-all}"
action="${5:-test}"
if [[ $# -gt 5 ]] || [[ "$mode" != all && "$mode" != ios && "$mode" != ios-1 &&
    "$mode" != ios-2 && "$mode" != ios-3 && "$mode" != ios-rest && "$mode" != ipad && "$mode" != tvos ]] ||
    [[ "$action" != test && "$action" != build-for-testing && "$action" != test-without-building ]]; then
    echo "Usage: $0 IOS_SIMULATOR TVOS_SIMULATOR DERIVED_DATA [all|ios|ios-1|ios-2|ios-3|ios-rest|ipad|tvos] [test|build-for-testing|test-without-building]" >&2
    exit 1
fi
ios_destination="id=$ios_simulator"
tvos_destination="id=$tvos_simulator"
architecture_args=()
if [[ "$action" == build-for-testing ]]; then
    # Building doesn't need a running simulator, only this machine's processor type.
    ios_destination="generic/platform=iOS Simulator"
    tvos_destination="generic/platform=tvOS Simulator"
    architecture_args=("ARCHS=$(uname -m)")
fi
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

if [[ -n "${CINEWISP_UI_TEST_RESULTS_DIR:-}" ]]; then
    mkdir -p "$CINEWISP_UI_TEST_RESULTS_DIR"
fi

# One test that hangs ends by itself, and the others still run.
time_limits=()
if [[ "$action" != build-for-testing ]]; then
    time_limits=(-test-timeouts-enabled YES -default-test-execution-time-allowance 300 -maximum-test-execution-time-allowance 600)
fi
# The tests see a variable with this prefix, without it.
if [[ -n "${CINEWISP_PHOTOGRAPHS:-}" ]]; then
    export TEST_RUNNER_CINEWISP_PHOTOGRAPHS="$CINEWISP_PHOTOGRAPHS"
fi

run_ios() {
    # Recorded durations balance these groups. Everything not listed, including new tests, runs in ios-rest.
    # Keep each under 20 minutes on GitHub: the longer the simulated iPhone runs, the likelier it takes so much
    # memory that a small machine stands still, and whichever test is running fails.
    local -a group_1=(
        CinewispUITests/ProfileUITests
        CinewispUITests/SignInUITests/testAPasswordIsAskedForWhenItIsNeeded
        CinewispUITests/SignInUITests/testManualAddressLoginCompletes
    )
    local -a group_2=(
        CinewispUITests/AccessibilityUITests
        CinewispUITests/LibraryUITests
    )
    local -a group_3=(
        CinewispUITests/PlaybackUITests
    )
    local -a selections=()
    local -a result_args=()
    local test_id
    local platform=ios
    [[ "$mode" == ipad ]] && platform=ipad
    if [[ -n "${CINEWISP_UI_TEST_RESULTS_DIR:-}" && "$action" != build-for-testing ]]; then
        result_args=(-resultBundlePath "$CINEWISP_UI_TEST_RESULTS_DIR/$platform.xcresult")
        # The result bundle already explains failures; a full system report takes most of a minute.
        result_args+=(-collect-test-diagnostics never)
    fi
    if [[ -n "${CINEWISP_UI_TEST:-}" ]]; then
        selections+=("-only-testing:CinewispUITests/$CINEWISP_UI_TEST")
    elif [[ "$mode" == ipad ]]; then
        # Tests named testIPad... are skipped on iPhone, so new ones are picked up here automatically.
        while IFS= read -r test_id; do
            selections+=("-only-testing:CinewispUITests/$test_id")
        done < <(
            cd "$(dirname "${BASH_SOURCE[0]}")/../Tests/UI/iOS" &&
                grep -oE 'func testIPad[A-Za-z0-9_]+' ./*.swift | sed -E 's|^\./(.*)\.swift:func |\1/|'
        )
        if [[ "${#selections[@]}" == 0 ]]; then
            echo "No iPad UI tests were found." >&2
            exit 1
        fi
    elif [[ "$mode" == ios-1 ]]; then
        for test_id in "${group_1[@]}"; do
            selections+=("-only-testing:$test_id")
        done
    elif [[ "$mode" == ios-2 ]]; then
        for test_id in "${group_2[@]}"; do
            selections+=("-only-testing:$test_id")
        done
    elif [[ "$mode" == ios-3 ]]; then
        for test_id in "${group_3[@]}"; do
            selections+=("-only-testing:$test_id")
        done
    else
        selections+=("-only-testing:CinewispTests" "-only-testing:CinewispUITests")
        if [[ "$mode" == ios-rest ]]; then
            for test_id in "${group_1[@]}" "${group_2[@]}" "${group_3[@]}"; do
                selections+=("-skip-testing:$test_id")
            done
        fi
    fi

    exec xcodebuild \
        -project Cinewisp.xcodeproj \
        -scheme Cinewisp \
        -configuration Debug \
        -destination "$ios_destination" \
        -derivedDataPath "$derived_data/ios" \
        "$action" \
        -showBuildTimingSummary \
        "${selections[@]}" \
        ${result_args[@]+"${result_args[@]}"} \
        ${time_limits[@]+"${time_limits[@]}"} \
        ${architecture_args[@]+"${architecture_args[@]}"} \
        CODE_SIGNING_ALLOWED=NO \
        COMPILER_INDEX_STORE_ENABLE=NO
}

run_tvos() {
    local -a result_args=()
    if [[ -n "${CINEWISP_UI_TEST_RESULTS_DIR:-}" && "$action" != build-for-testing ]]; then
        result_args=(-resultBundlePath "$CINEWISP_UI_TEST_RESULTS_DIR/tvos.xcresult")
        # The result bundle already explains failures; a full system report takes most of a minute.
        result_args+=(-collect-test-diagnostics never)
    fi
    exec xcodebuild \
        -project Cinewisp.xcodeproj \
        -scheme CinewispTV \
        -configuration Debug \
        -destination "$tvos_destination" \
        -derivedDataPath "$derived_data/tvos" \
        "$action" \
        -showBuildTimingSummary \
        "-only-testing:CinewispTVUITests${CINEWISP_UI_TEST:+/$CINEWISP_UI_TEST}" \
        ${result_args[@]+"${result_args[@]}"} \
        ${time_limits[@]+"${time_limits[@]}"} \
        ${architecture_args[@]+"${architecture_args[@]}"} \
        CODE_SIGNING_ALLOWED=NO \
        COMPILER_INDEX_STORE_ENABLE=NO
}

if [[ "$mode" == ios* || "$mode" == ipad ]]; then
    echo "==> Testing $mode UI"
    run_ios
    exit 0
elif [[ "$mode" == tvos ]]; then
    echo "==> Testing tvOS UI"
    run_tvos
    exit 0
fi

echo "==> Testing iOS and tvOS UI in parallel"
run_ios >"$derived_data/ios.log" 2>&1 &
ios_pid=$!
run_tvos >"$derived_data/tvos.log" 2>&1 &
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
