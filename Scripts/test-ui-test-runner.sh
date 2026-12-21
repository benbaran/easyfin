#!/usr/bin/env bash

set -euo pipefail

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
echo "UI test runner checks passed."
