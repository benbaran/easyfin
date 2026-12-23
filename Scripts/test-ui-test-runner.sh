#!/usr/bin/env bash

set -euo pipefail

unset EASYFIN_UI_TEST_RESULTS_DIR
unset EASYFIN_IOS_WAIT_FOR_BOOT

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/easyfin-ui-runner-test.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT
mkdir "$test_dir/bin"

cat >"$test_dir/bin/xcodebuild" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

if [[ "${MOCK_EXPECT_CONCURRENCY:-0}" != 1 ]]; then
    printf '%s\n' "$@" >"$MOCK_DIR/args"
fi
while [[ "$1" != "-scheme" ]]; do shift; done
scheme="$2"
if [[ -n "${EASYFIN_UI_TEST_RESULTS_DIR:-}" ]]; then
    case "$scheme" in
        EasyFin) result="$EASYFIN_UI_TEST_RESULTS_DIR/ios.xcresult" ;;
        EasyFinTV) result="$EASYFIN_UI_TEST_RESULTS_DIR/tvos.xcresult" ;;
    esac
    mkdir "$result"
    echo "test result" >"$result/data"
fi
if [[ "$scheme" == "EasyFin" ]]; then
    other="EasyFinTV"
else
    other="EasyFin"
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
    for scheme in EasyFin EasyFinTV; do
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
run_case ios-failure EasyFin
run_case tvos-failure EasyFinTV
run_single_case ios EasyFin EasyFinTV ""
run_single_case ios EasyFin EasyFinTV EasyFin
run_single_case ios-long EasyFin EasyFinTV ""
run_single_case ios-long EasyFin EasyFinTV EasyFin
run_single_case ios-rest EasyFin EasyFinTV ""
run_single_case ios-rest EasyFin EasyFinTV EasyFin
run_single_case tvos EasyFinTV EasyFin ""
run_single_case tvos EasyFinTV EasyFin EasyFinTV
for mode in ios-long ios-rest tvos; do
    case_dir="$test_dir/results-$mode"
    mkdir "$case_dir"
    result_dir="$case_dir/results"
    if [[ "$mode" == tvos ]]; then
        scheme=EasyFinTV
        bundle=tvos.xcresult
    else
        scheme=EasyFin
        bundle=ios.xcresult
    fi
    if PATH="$test_dir/bin:$PATH" MOCK_DIR="$case_dir" MOCK_FAIL_SCHEME="$scheme" \
        EASYFIN_UI_TEST_RESULTS_DIR="$result_dir" \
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
if ! grep -Fxq -- '-only-testing:EasyFinUITests' "$test_dir/ios-success/args" ||
    grep -q '^-skip-testing:' "$test_dir/ios-success/args"; then
    echo "Full iPhone validation must run the complete suite." >&2
    exit 1
fi
grep '^-only-testing:' "$test_dir/ios-long-success/args" | sed 's/^-only-testing://' | sort >"$test_dir/long"
grep '^-skip-testing:' "$test_dir/ios-rest-success/args" | sed 's/^-skip-testing://' | sort >"$test_dir/skipped"
if [[ ! -s "$test_dir/long" ]] || ! cmp -s "$test_dir/long" "$test_dir/skipped" ||
    [[ "$(uniq "$test_dir/long" | wc -l)" != "$(wc -l <"$test_dir/long")" ]] ||
    ! grep -Fxq -- '-only-testing:EasyFinUITests' "$test_dir/ios-rest-success/args"; then
    echo "iPhone shards must select complementary test sets." >&2
    exit 1
fi
if bash "$repo_root/Scripts/run-ui-tests.sh" ios tvos "$test_dir" invalid >"$test_dir/output" 2>&1; then
    echo "Expected the runner to reject an invalid platform." >&2
    exit 1
fi

mkdir "$test_dir/selection-bin"
cat >"$test_dir/devices.json" <<'EOF'
{
  "devices": {
    "com.apple.CoreSimulator.SimRuntime.iOS-27-0": [
      {"name": "EasyFin Demo", "udid": "demo", "isAvailable": true}
    ],
    "com.apple.CoreSimulator.SimRuntime.iOS-27-2": [
      {"name": "iPhone 17", "udid": "new", "isAvailable": true}
    ]
  }
}
EOF
cat >"$test_dir/selection-bin/xcrun" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ "$*" == "simctl list devices available -j" ]]; then
    cat "$MOCK_DEVICES"
elif [[ "$*" == "simctl bootstatus new -b" ]]; then
    echo "$*" >"$MOCK_BOOT_CALL"
    if [[ "${MOCK_FAIL_BOOT:-0}" == 1 ]]; then
        exit 1
    fi
    touch "$MOCK_BOOTED"
else
    echo "Unexpected xcrun arguments: $*" >&2
    exit 1
fi
EOF
cat >"$test_dir/selection-bin/xcodebuild" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${EASYFIN_IOS_WAIT_FOR_BOOT:-0}" == 1 && ! -f "$MOCK_BOOTED" ]]; then
    echo "xcodebuild started before the simulator finished booting." >&2
    exit 1
fi
while [[ $# -gt 0 ]]; do
    case "$1" in
        -destination) echo "$2" >"$MOCK_DESTINATION"; shift ;;
        -derivedDataPath) derived_data="$2"; shift ;;
    esac
    shift
done
manifest="$derived_data/Build/Products/Debug-iphonesimulator/EasyFin.app/PrivacyInfo.xcprivacy"
mkdir -p "$(dirname "$manifest")"
cp "$MOCK_REPO/EasyFin/PrivacyInfo.xcprivacy" "$manifest"
EOF
chmod +x "$test_dir/selection-bin/xcrun" "$test_dir/selection-bin/xcodebuild"

run_selection_case() {
    local name="$1"
    local runtime="$2"
    local destination="$3"
    local output="$test_dir/$name.output"
    if PATH="$test_dir/selection-bin:$PATH" MOCK_DEVICES="$test_dir/devices.json" \
        MOCK_DESTINATION="$test_dir/$name.destination" MOCK_REPO="$repo_root" \
        EASYFIN_IOS_SIMULATOR_RUNTIME="$runtime" \
        bash "$repo_root/Scripts/validate.sh" ios >"$output" 2>&1; then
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
run_selection_case pinned com.apple.CoreSimulator.SimRuntime.iOS-27-2 new
run_selection_case unavailable com.apple.CoreSimulator.SimRuntime.iOS-27-3 ""

for boot_mode in ios-long ios-rest; do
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
            EASYFIN_IOS_SIMULATOR_RUNTIME=com.apple.CoreSimulator.SimRuntime.iOS-27-2 \
            EASYFIN_IOS_WAIT_FOR_BOOT=1 \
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
echo "UI test runner checks passed."
