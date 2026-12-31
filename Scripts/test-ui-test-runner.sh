#!/usr/bin/env bash

set -euo pipefail

unset CINEWISP_UI_TEST_RESULTS_DIR
unset CINEWISP_IOS_SIMULATOR_RUNTIME
unset CINEWISP_TVOS_SIMULATOR_RUNTIME
unset CINEWISP_UI_DERIVED_DATA
unset CINEWISP_UI_TEST

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/cinewisp-ui-runner-test.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT
mkdir "$test_dir/bin"
export CINEWISP_LOCAL_DERIVED_DATA="$test_dir/local-build"

cat >"$test_dir/bin/xcodebuild" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

if [[ "${MOCK_EXPECT_CONCURRENCY:-0}" != 1 ]]; then
    printf '%s\n' "$@" >"$MOCK_DIR/args"
fi
while [[ "$1" != "-scheme" ]]; do shift; done
scheme="$2"
if [[ -n "${CINEWISP_UI_TEST_RESULTS_DIR:-}" ]]; then
    case "$scheme" in
        Cinewisp)
            result="$CINEWISP_UI_TEST_RESULTS_DIR/ios.xcresult"
            if grep -q '^-only-testing:.*/testIPad' "$MOCK_DIR/args"; then
                result="$CINEWISP_UI_TEST_RESULTS_DIR/ipad.xcresult"
            fi
            ;;
        CinewispTV) result="$CINEWISP_UI_TEST_RESULTS_DIR/tvos.xcresult" ;;
    esac
    mkdir "$result"
    echo "test result" >"$result/data"
fi
if [[ "$scheme" == "Cinewisp" ]]; then
    other="CinewispTV"
else
    other="Cinewisp"
fi
touch "$MOCK_DIR/$scheme.started"
if [[ "${MOCK_EXPECT_CONCURRENCY:-0}" == 1 ]]; then
    for _ in {1..100}; do
        [[ -f "$MOCK_DIR/$other.started" ]] && break
        sleep 0.05
    done
    if [[ ! -f "$MOCK_DIR/$other.started" ]]; then
        echo "$scheme did not run concurrently" >&2
        exit 1
    fi
fi
echo "$scheme finished"
[[ "${MOCK_FAIL_SCHEME:-}" != "$scheme" ]]
EOF
chmod +x "$test_dir/bin/xcodebuild"

run_case() {
    local name="$1"
    local fail_scheme="$2"
    local case_dir="$test_dir/$name"
    mkdir "$case_dir"
    if PATH="$test_dir/bin:$PATH" MOCK_DIR="$case_dir" MOCK_FAIL_SCHEME="$fail_scheme" MOCK_EXPECT_CONCURRENCY=1 \
        bash "$repo_root/Scripts/run-ui-tests.sh" ios tvos "$case_dir" >"$case_dir/output" 2>&1; then
        if [[ -n "$fail_scheme" ]]; then
            echo "$name: expected the runner to fail" >&2
            exit 1
        fi
    elif [[ -z "$fail_scheme" ]]; then
        cat "$case_dir/output" >&2
        echo "$name: expected the runner to succeed" >&2
        exit 1
    fi
    for scheme in Cinewisp CinewispTV; do
        if ! grep -q "$scheme finished" "$case_dir/output"; then
            echo "$name: missing $scheme output" >&2
            exit 1
        fi
    done
}

run_single_case() {
    local mode="$1"
    local scheme="$2"
    local other="$3"
    local fail_scheme="$4"
    local case_dir="$test_dir/$mode-${fail_scheme:-success}"
    mkdir "$case_dir"
    if PATH="$test_dir/bin:$PATH" MOCK_DIR="$case_dir" MOCK_FAIL_SCHEME="$fail_scheme" \
        bash "$repo_root/Scripts/run-ui-tests.sh" ios tvos "$case_dir" "$mode" >"$case_dir/output" 2>&1; then
        if [[ -n "$fail_scheme" ]]; then
            echo "$mode: expected the runner to fail" >&2
            exit 1
        fi
    elif [[ -z "$fail_scheme" ]]; then
        cat "$case_dir/output" >&2
        echo "$mode: expected the runner to succeed" >&2
        exit 1
    fi
    if [[ ! -f "$case_dir/$scheme.started" || -f "$case_dir/$other.started" ]] ||
        ! grep -q "$scheme finished" "$case_dir/output"; then
        echo "$mode: unexpected platform execution or output" >&2
        exit 1
    fi
}

run_case success ""
run_case ios-failure Cinewisp
run_case tvos-failure CinewispTV
run_single_case ios Cinewisp CinewispTV ""
run_single_case ios Cinewisp CinewispTV Cinewisp
run_single_case ios-1 Cinewisp CinewispTV ""
run_single_case ios-1 Cinewisp CinewispTV Cinewisp
run_single_case ios-2 Cinewisp CinewispTV ""
run_single_case ios-2 Cinewisp CinewispTV Cinewisp
run_single_case ios-3 Cinewisp CinewispTV ""
run_single_case ios-3 Cinewisp CinewispTV Cinewisp
run_single_case ios-rest Cinewisp CinewispTV ""
run_single_case ios-rest Cinewisp CinewispTV Cinewisp
run_single_case ipad Cinewisp CinewispTV ""
run_single_case ipad Cinewisp CinewispTV Cinewisp
run_single_case tvos CinewispTV Cinewisp ""
run_single_case tvos CinewispTV Cinewisp CinewispTV
for mode in ios-1 ios-2 ios-3 ios-rest ipad tvos; do
    case_dir="$test_dir/results-$mode"
    mkdir "$case_dir"
    result_dir="$case_dir/results"
    if [[ "$mode" == tvos ]]; then
        scheme=CinewispTV
        bundle=tvos.xcresult
    else
        scheme=Cinewisp
        bundle=ios.xcresult
        [[ "$mode" == ipad ]] && bundle=ipad.xcresult
    fi
    if PATH="$test_dir/bin:$PATH" MOCK_DIR="$case_dir" MOCK_FAIL_SCHEME="$scheme" \
        CINEWISP_UI_TEST_RESULTS_DIR="$result_dir" \
        bash "$repo_root/Scripts/run-ui-tests.sh" ios tvos "$case_dir" "$mode" >"$case_dir/output" 2>&1; then
        echo "$mode: expected failed tests to remain failed." >&2
        exit 1
    fi
    if [[ ! -f "$result_dir/$bundle/data" ]] ||
        ! grep -Fxq -- '-resultBundlePath' "$case_dir/args" ||
        ! grep -Fxq -- "$result_dir/$bundle" "$case_dir/args"; then
        echo "$mode: missing retained test result." >&2
        exit 1
    fi
done
if grep -Fxq -- '-resultBundlePath' "$test_dir/ios-success/args" ||
    grep -Fxq -- '-resultBundlePath' "$test_dir/tvos-success/args"; then
    echo "UI test results should use Xcode's default location unless configured." >&2
    exit 1
fi
if ! grep -Fxq -- '-only-testing:CinewispUITests' "$test_dir/ios-success/args" ||
    ! grep -Fxq -- '-only-testing:CinewispTests' "$test_dir/ios-success/args" ||
    grep -q '^-skip-testing:' "$test_dir/ios-success/args"; then
    echo "Full iPhone validation must run the complete suite." >&2
    exit 1
fi
cat "$test_dir/ios-1-success/args" "$test_dir/ios-2-success/args" "$test_dir/ios-3-success/args" |
    grep '^-only-testing:' | sed 's/^-only-testing://' | sort >"$test_dir/long"
grep '^-skip-testing:' "$test_dir/ios-rest-success/args" | sed 's/^-skip-testing://' | sort >"$test_dir/skipped"
if [[ ! -s "$test_dir/long" ]] || ! cmp -s "$test_dir/long" "$test_dir/skipped" ||
    [[ "$(uniq "$test_dir/long" | wc -l)" != "$(wc -l <"$test_dir/long")" ]] ||
    ! grep -Fxq -- '-only-testing:CinewispTests' "$test_dir/ios-rest-success/args" ||
    ! grep -Fxq -- '-only-testing:CinewispUITests' "$test_dir/ios-rest-success/args"; then
    echo "iPhone shards must select complementary test sets." >&2
    exit 1
fi
# A misspelled or renamed test would otherwise be left out of its group without an error.
while IFS=/ read -r target class test; do
    [[ "$target" == CinewispTests ]] && folder=App || folder=UI/iOS
    file="$(find "$repo_root/Tests/$folder" -name "$class.swift")"
    if [[ ! -f "$file" ]] || { [[ -n "$test" ]] && ! grep -q "func $test()" "$file"; }; then
        echo "The iPhone test groups list $class${test:+/$test}, which doesn't exist." >&2
        exit 1
    fi
done <"$test_dir/long"
# iPad-only tests are skipped on iPhone, so the iPad run must select every one of them.
if [[ "$(grep -c '^-only-testing:CinewispUITests/[A-Za-z]*/testIPad' "$test_dir/ipad-success/args")" != \
    "$(grep -h 'userInterfaceIdiom == .pad else' "$repo_root"/Tests/UI/iOS/*.swift | wc -l | tr -d ' ')" ]]; then
    echo "The iPad run must select every iPad-only test; name them testIPad..." >&2
    exit 1
fi
export CINEWISP_UI_TEST=SomeTests/testExample
for expected in "ios Cinewisp CinewispTV CinewispUITests" "tvos CinewispTV Cinewisp CinewispTVUITests"; do
    read -r mode scheme other bundle <<<"$expected"
    rm -rf "$test_dir/$mode-success"
    run_single_case "$mode" "$scheme" "$other" ""
    if [[ "$(grep '^-only-testing:' "$test_dir/$mode-success/args")" != "-only-testing:$bundle/$CINEWISP_UI_TEST" ]]; then
        echo "$mode: expected only the requested test to be selected." >&2
        exit 1
    fi
done
unset CINEWISP_UI_TEST
if bash "$repo_root/Scripts/run-ui-tests.sh" ios tvos "$test_dir" invalid >"$test_dir/output" 2>&1; then
    echo "Expected the runner to reject an invalid platform." >&2
    exit 1
fi

mkdir "$test_dir/selection-bin"
cat >"$test_dir/devices.json" <<'EOF'
{
  "devices": {
    "com.apple.CoreSimulator.SimRuntime.iOS-27-0": [
      {"name": "Cinewisp Demo", "udid": "demo", "isAvailable": true}
    ],
    "com.apple.CoreSimulator.SimRuntime.iOS-27-2": [
      {"name": "iPad (A16)", "udid": "pad", "isAvailable": true},
      {"name": "iPhone 17", "udid": "new", "isAvailable": true}
    ],
    "com.apple.CoreSimulator.SimRuntime.tvOS-27-2": [
      {"name": "Apple TV", "udid": "tv", "isAvailable": true}
    ]
  }
}
EOF
cat >"$test_dir/selection-bin/xcrun" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ "$*" == "simctl list devices available -j" ]]; then
    cat "$MOCK_DEVICES"
elif [[ "$*" == "simctl bootstatus new -b" || "$*" == "simctl bootstatus demo -b" || "$*" == "simctl bootstatus tv -b" ||
    "$*" == "simctl bootstatus pad -b" ]]; then
    echo "$*" >"$MOCK_BOOT_CALL"
    if [[ "${MOCK_FAIL_BOOT:-0}" == 1 ]]; then
        exit 1
    fi
    touch "$MOCK_BOOTED"
elif [[ "$*" == "simctl io "*" screenshot --type=jpeg "* ]]; then
    size=110000
    if [[ -n "${MOCK_STUCK_SCREENS:-}" && "$(cat "$MOCK_BOOTED.restarts" 2>/dev/null | wc -l)" -lt "$MOCK_STUCK_SCREENS" ]]; then
        size=65000
    fi
    head -c "$size" /dev/zero >"${!#}"
elif [[ "$*" == "simctl shutdown "* ]]; then
    echo restarted >>"$MOCK_BOOTED.restarts"
else
    echo "Unexpected xcrun arguments: $*" >&2
    exit 1
fi
EOF
cat >"$test_dir/selection-bin/xcodebuild" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
arguments="$*"
if [[ "$arguments" == *" build-for-testing "* ]]; then
    if [[ "$arguments" != *"generic/platform="*" Simulator "* || "$arguments" != *" ARCHS="* ]]; then
        echo "Building must not depend on a running simulator." >&2
        exit 1
    fi
elif [[ ! -f "$MOCK_BOOTED" ]]; then
    echo "xcodebuild started before the simulator finished booting." >&2
    exit 1
fi
action=""
scheme=""
result=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        -destination) echo "$2" >"$MOCK_DESTINATION"; shift ;;
        -derivedDataPath) derived_data="$2"; shift ;;
        -scheme) scheme="$2"; shift ;;
        -resultBundlePath) result="$2"; shift ;;
        test|build-for-testing|test-without-building) action="$1" ;;
    esac
    shift
done
if [[ -n "${MOCK_ACTION_LOG:-}" ]]; then
    printf '%s:%s\n' "$action" "$derived_data" >>"$MOCK_ACTION_LOG"
fi
if [[ "$action" == test-without-building && ! -f "$derived_data/prepared-build" ]]; then
    echo "Tests did not reuse the prepared build." >&2
    exit 1
fi
if [[ "$scheme" == Cinewisp ]]; then
    manifest="$derived_data/Build/Products/Debug-iphonesimulator/Cinewisp.app/PrivacyInfo.xcprivacy"
    source="$MOCK_REPO/iOS/PrivacyInfo.xcprivacy"
    extension="$(dirname "$manifest")/PlugIns/CinewispWidget.appex/PrivacyInfo.xcprivacy"
    extension_source="$MOCK_REPO/Widget/PrivacyInfo.xcprivacy"
else
    manifest="$derived_data/Build/Products/Debug-appletvsimulator/CinewispTV.app/PrivacyInfo.xcprivacy"
    source="$MOCK_REPO/tvOS/PrivacyInfo.xcprivacy"
    extension="$(dirname "$manifest")/PlugIns/CinewispTopShelf.appex/PrivacyInfo.xcprivacy"
    extension_source="$MOCK_REPO/TopShelf/PrivacyInfo.xcprivacy"
fi
mkdir -p "$(dirname "$extension")"
cp "$extension_source" "$extension"
mkdir -p "$(dirname "$manifest")"
cp "$source" "$manifest"
if [[ "$action" == build-for-testing ]]; then
    touch "$derived_data/prepared-build"
elif [[ -n "$result" ]]; then
    mkdir "$result"
    echo result >"$result/data"
fi
if [[ "${MOCK_FAIL_PHASE:-}" == "$action" ]]; then
    echo "Mock $action failure" >&2
    exit 1
fi
EOF
chmod +x "$test_dir/selection-bin/xcrun" "$test_dir/selection-bin/xcodebuild"

run_selection_case() {
    local name="$1"
    local runtime="$2"
    local destination="$3"
    local mode="${4:-ios}"
    local output="$test_dir/$name.output"
    if PATH="$test_dir/selection-bin:$PATH" MOCK_DEVICES="$test_dir/devices.json" \
        MOCK_DESTINATION="$test_dir/$name.destination" MOCK_REPO="$repo_root" \
        MOCK_BOOT_CALL="$test_dir/$name.boot-call" MOCK_BOOTED="$test_dir/$name.booted" \
        CINEWISP_IOS_SIMULATOR_RUNTIME="$runtime" \
        bash "$repo_root/Scripts/validate.sh" "$mode" >"$output" 2>&1; then
        if [[ -z "$destination" ]] || [[ "$(cat "$test_dir/$name.destination")" != "id=$destination" ]]; then
            echo "$name: selected the wrong simulator." >&2
            exit 1
        fi
    elif [[ -n "$destination" ]]; then
        cat "$output" >&2
        echo "$name: expected simulator validation to succeed." >&2
        exit 1
    elif ! grep -Fq "No iPhone simulator is available for UI tests with runtime $runtime." "$output"; then
        cat "$output" >&2
        echo "$name: missing runtime error." >&2
        exit 1
    fi
}

run_selection_case default "" demo
if [[ ! -d "$CINEWISP_LOCAL_DERIVED_DATA/ios" ]]; then
    echo "Local validation must keep build output for the next run." >&2
    exit 1
fi
run_selection_case pinned com.apple.CoreSimulator.SimRuntime.iOS-27-2 new
run_selection_case ipad com.apple.CoreSimulator.SimRuntime.iOS-27-2 pad ipad
run_selection_case unavailable com.apple.CoreSimulator.SimRuntime.iOS-27-3 ""

for tvos_runtime in tvOS-27-2 tvOS-27-3; do
    output="$test_dir/$tvos_runtime.output"
    status=0
    PATH="$test_dir/selection-bin:$PATH" MOCK_DEVICES="$test_dir/devices.json" \
        MOCK_DESTINATION="$test_dir/$tvos_runtime.destination" MOCK_REPO="$repo_root" \
        MOCK_BOOT_CALL="$test_dir/$tvos_runtime.boot-call" MOCK_BOOTED="$test_dir/$tvos_runtime.booted" \
        CINEWISP_TVOS_SIMULATOR_RUNTIME="com.apple.CoreSimulator.SimRuntime.$tvos_runtime" \
        bash "$repo_root/Scripts/validate.sh" tvos >"$output" 2>&1 || status=$?
    if [[ "$tvos_runtime" == tvOS-27-2 ]]; then
        if [[ "$status" != 0 || "$(cat "$test_dir/$tvos_runtime.destination")" != "id=tv" ]]; then
            cat "$output" >&2
            echo "Expected the pinned Apple TV simulator to be selected." >&2
            exit 1
        fi
    elif [[ "$status" == 0 ]] ||
        ! grep -Fq "No Apple TV simulator is available for UI tests with runtime" "$output"; then
        cat "$output" >&2
        echo "Expected an unavailable Apple TV runtime to be rejected." >&2
        exit 1
    fi
done

for boot_mode in ios-1 ios-2 ios-3 ios-rest; do
    for boot_result in success failure; do
        boot_call="$test_dir/$boot_mode-$boot_result.boot-call"
        booted="$test_dir/$boot_mode-$boot_result.booted"
        destination="$test_dir/$boot_mode-$boot_result.boot-destination"
        output="$test_dir/$boot_mode-$boot_result.boot-output"
        fail_boot=0
        [[ "$boot_result" == failure ]] && fail_boot=1
        if PATH="$test_dir/selection-bin:$PATH" MOCK_DEVICES="$test_dir/devices.json" \
            MOCK_DESTINATION="$destination" MOCK_REPO="$repo_root" \
            MOCK_BOOT_CALL="$boot_call" MOCK_BOOTED="$booted" MOCK_FAIL_BOOT="$fail_boot" \
            CINEWISP_IOS_SIMULATOR_RUNTIME=com.apple.CoreSimulator.SimRuntime.iOS-27-2 \
            bash "$repo_root/Scripts/validate.sh" "$boot_mode" >"$output" 2>&1; then
            if [[ "$boot_result" != success || "$(cat "$destination")" != "id=new" ]]; then
                echo "$boot_mode $boot_result: unexpected simulator validation success." >&2
                exit 1
            fi
        elif [[ "$boot_result" != failure ]] ||
            [[ -e "$destination" ]] ||
            ! grep -Fq "iPhone simulator failed to boot; UI tests were not run." "$output"; then
            cat "$output" >&2
            echo "$boot_mode $boot_result: simulator boot failure was not handled correctly." >&2
            exit 1
        fi
        if [[ ! -f "$boot_call" ]] || [[ "$(cat "$boot_call")" != "simctl bootstatus new -b" ]]; then
            echo "$boot_mode $boot_result: expected a boot-status check for the selected simulator." >&2
            exit 1
        fi
    done
done

run_phase() {
    local phase="$1"
    PATH="$test_dir/selection-bin:$PATH" MOCK_DEVICES="$test_dir/devices.json" \
        MOCK_DESTINATION="$phase_dir/destination" MOCK_REPO="$repo_root" \
        MOCK_BOOT_CALL="$phase_dir/boot-call" MOCK_BOOTED="$phase_dir/booted" \
        MOCK_ACTION_LOG="$phase_dir/actions" MOCK_FAIL_PHASE="${fail_phase:-}" \
        MOCK_FAIL_BOOT="${phase_fail_boot:-0}" MOCK_STUCK_SCREENS="${stuck_screens:-}" \
        CINEWISP_SCREEN_CHECK_INTERVAL=0 \
        CINEWISP_IOS_SIMULATOR_RUNTIME=com.apple.CoreSimulator.SimRuntime.iOS-27-2 \
        CINEWISP_UI_DERIVED_DATA="$phase_dir/build" \
        CINEWISP_UI_TEST_RESULTS_DIR="$phase_dir/results" GITHUB_STEP_SUMMARY="$phase_dir/summary" \
        bash "$repo_root/Scripts/validate.sh" "$phase_mode" "$phase" >"$phase_dir/$phase.output" 2>&1
}

for phase_mode in ios-1 ios-2 ios-3 ios-rest ipad tvos; do
    phase_dir="$test_dir/phases-$phase_mode"
    mkdir "$phase_dir"
    fail_phase=""
    if run_phase test; then
        echo "$phase_mode: tests must require a build and simulator preparation." >&2
        exit 1
    fi
    if [[ -f "$phase_dir/actions" ]]; then
        echo "$phase_mode: tests ran before building." >&2
        exit 1
    fi
    phase_fail_boot=1
    if run_phase prepare || [[ -f "$phase_dir/build/.cinewisp-ui-state" ]]; then
        echo "$phase_mode: failed preparation must not leave reusable state." >&2
        exit 1
    fi
    phase_fail_boot=0
    stuck_screens=5
    if run_phase prepare || [[ "$(wc -l <"$phase_dir/booted.restarts")" -ne 3 ]]; then
        echo "$phase_mode: a simulator that never shows its home screen must fail preparation." >&2
        exit 1
    fi
    rm "$phase_dir/booted.restarts"
    stuck_screens=1
    if ! run_phase prepare || [[ "$(wc -l <"$phase_dir/booted.restarts")" -ne 1 ]]; then
        echo "$phase_mode: a simulator stuck on its startup screen must be started again." >&2
        exit 1
    fi
    rm "$phase_dir/build/.cinewisp-ui-state"
    stuck_screens=""
    platform=ios
    bundle=ios
    [[ "$phase_mode" == tvos ]] && platform=tvos && bundle=tvos
    [[ "$phase_mode" == ipad ]] && bundle=ipad
    for phase in build prepare test privacy; do
        run_phase "$phase" || {
            cat "$phase_dir/$phase.output" >&2
            exit 1
        }
        if [[ "$phase" == build ]] && run_phase test; then
            echo "$phase_mode: tests must require simulator preparation." >&2
            exit 1
        fi
        if [[ "$phase" == build && -d "$phase_dir/results/$bundle.xcresult" ]]; then
            echo "$phase_mode: building must not create the test result bundle." >&2
            exit 1
        fi
    done
    if [[ "$(cat "$phase_dir/actions")" != \
        "$(printf 'build-for-testing:%s/%s\ntest-without-building:%s/%s' \
            "$phase_dir/build" "$platform" "$phase_dir/build" "$platform")" ]] ||
        [[ ! -f "$phase_dir/results/$bundle.xcresult/data" ]] ||
        ! grep -q "$phase_mode / privacy" "$phase_dir/summary"; then
        echo "$phase_mode: phase execution, result retention, or timing summary is incorrect." >&2
        exit 1
    fi
    fail_phase=test-without-building
    rm -f "$phase_dir/results/$bundle.xcresult/data"
    rmdir "$phase_dir/results/$bundle.xcresult"
    if run_phase test; then
        echo "$phase_mode: failed test execution must fail the phase." >&2
        exit 1
    fi
    if [[ ! -f "$phase_dir/results/$bundle.xcresult/data" ]] ||
        ! grep -q 'Result: failed' "$phase_dir/summary"; then
        echo "$phase_mode: failed test results and timing must remain available." >&2
        exit 1
    fi
    fail_phase=build-for-testing
    if run_phase build; then
        echo "$phase_mode: failed compilation must fail the phase." >&2
        exit 1
    fi
    if [[ -f "$phase_dir/build/.cinewisp-ui-build" ]] || run_phase test; then
        echo "$phase_mode: failed builds must not permit stale test execution." >&2
        exit 1
    fi
    fail_phase=""
    rm "$phase_dir/build/.cinewisp-ui-state"
    printf 'wrong-mode\nnew\ntv\n' >"$phase_dir/build/.cinewisp-ui-state"
    echo "$phase_mode" >"$phase_dir/build/.cinewisp-ui-build"
    if run_phase test; then
        echo "$phase_mode: a mismatched preparation must be rejected." >&2
        exit 1
    fi
    printf '%s\nnew\ntv\n' "$phase_mode" >"$phase_dir/build/.cinewisp-ui-state"
    echo wrong-mode >"$phase_dir/build/.cinewisp-ui-build"
    if run_phase test; then
        echo "$phase_mode: a mismatched build must be rejected." >&2
        exit 1
    fi
done
if bash "$repo_root/Scripts/validate.sh" ios-1 build >"$test_dir/no-build-dir.output" 2>&1 ||
    bash "$repo_root/Scripts/validate.sh" core build >"$test_dir/invalid-phase.output" 2>&1; then
    echo "Invalid or unshared validation phases must be rejected." >&2
    exit 1
fi
echo "UI test runner checks passed."
