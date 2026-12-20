#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/easyfin-ui-runner-test.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT
mkdir "$test_dir/bin"

cat >"$test_dir/bin/xcodebuild" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

while [[ "$1" != "-scheme" ]]; do shift; done
scheme="$2"
if [[ "$scheme" == "EasyFin" ]]; then
    other="EasyFinTV"
else
    other="EasyFin"
fi
touch "$MOCK_DIR/$scheme.started"
for _ in {1..100}; do
    [[ -f "$MOCK_DIR/$other.started" ]] && break
    sleep 0.05
done
if [[ ! -f "$MOCK_DIR/$other.started" ]]; then
    echo "$scheme did not run concurrently" >&2
    exit 1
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
    if PATH="$test_dir/bin:$PATH" MOCK_DIR="$case_dir" MOCK_FAIL_SCHEME="$fail_scheme" \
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

run_case success ""
run_case ios-failure EasyFin
run_case tvos-failure EasyFinTV
echo "UI test runner checks passed."
