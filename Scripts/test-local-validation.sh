#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/easyfin-local-validation-test.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT
mkdir -p "$test_dir/repo/Scripts" "$test_dir/repo/.githooks" "$test_dir/bin"
cp "$repo_root/Scripts/validate-local.sh" "$test_dir/repo/Scripts/"
cp "$repo_root/.githooks/pre-push" "$test_dir/repo/.githooks/"
printf '1\n' >"$test_dir/tool-version"
printf '{"runtimes":[{"identifier":"ios","version":"27.2","buildversion":"1","isAvailable":true}]}\n' \
    >"$test_dir/runtimes"
printf '{"devices":{"ios":[{"udid":"iphone","name":"iPhone","isAvailable":true,"state":"Booted"}]}}\n' \
    >"$test_dir/devices"

for tool in swift swiftlint xcodebuild; do
    cat >"$test_dir/bin/$tool" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s ' "$(basename "$0")"
cat "$MOCK_ROOT/tool-version"
EOF
    chmod +x "$test_dir/bin/$tool"
done
cat >"$test_dir/bin/xcrun" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case "$*" in
    bash\ *)
        shift
        exec /usr/bin/xcrun /usr/bin/env PATH="$MOCK_PATH" bash "$@"
        ;;
    "--find swift") echo "$MOCK_ROOT/bin/swift" ;;
    "simctl list runtimes -j") cat "$MOCK_ROOT/runtimes" ;;
    "simctl list devices available -j") cat "$MOCK_ROOT/devices" ;;
    *) echo "Unexpected xcrun arguments: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$test_dir/bin/xcrun"
cat >"$test_dir/repo/Scripts/validate.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo run >>"$MOCK_ROOT/calls"
if [[ -f "$MOCK_ROOT/fail" ]]; then
    echo "Mock validation failed" >&2
    exit 1
fi
if [[ -f "$MOCK_ROOT/mutate" ]]; then
    echo changed-during-validation >>source.swift
fi
EOF
cp "$repo_root/Makefile" "$test_dir/repo/Makefile"
printf 'source\n' >"$test_dir/repo/source.swift"
printf 'ignored/\n' >"$test_dir/repo/.gitignore"
export MOCK_ROOT="$test_dir"
export PATH="$test_dir/bin:$PATH"
export MOCK_PATH="$PATH"
cd "$test_dir/repo"
git init -q
git checkout -qb feature/test
git add .
git -c user.name=Test -c user.email=test@example.invalid commit -qm fixture \
    -m 'Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>'

expect_runs() {
    local expected="$1"
    local actual
    actual="$(wc -l <"$test_dir/calls" | tr -d ' ')"
    if [[ "$actual" != "$expected" ]]; then
        echo "Expected $expected full validations; found $actual." >&2
        exit 1
    fi
}

run_local() {
    xcrun bash Scripts/validate-local.sh "$1" >"$test_dir/output" 2>&1 || {
        cat "$test_dir/output" >&2
        exit 1
    }
}

expect_blocked_push() {
    local sha="$1"
    local message="$2"
    if printf 'refs/heads/feature/test %s refs/heads/feature/test %s\n' "$sha" "$sha" |
        bash .githooks/pre-push >"$test_dir/output" 2>&1; then
        echo "Expected push to be blocked." >&2
        exit 1
    fi
    grep -q "$message" "$test_dir/output"
}

make validate >"$test_dir/output" 2>&1 || {
    cat "$test_dir/output" >&2
    exit 1
}
expect_runs 1
head="$(git rev-parse HEAD)"
printf 'refs/heads/feature/test %s refs/heads/feature/test %s\n' "$head" "$head" |
    bash .githooks/pre-push >"$test_dir/output" 2>&1
expect_runs 1
grep -q 'Reusing successful full local validation' "$test_dir/output"
run_local fresh
expect_runs 2

echo changed >>source.swift
expect_blocked_push "$head" 'commit or stash tracked changes'
expect_runs 2
run_local reuse
expect_runs 3
git add source.swift
git -c user.name=Test -c user.email=test@example.invalid commit -qm change \
    -m 'Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>'
run_local reuse
expect_runs 3
expect_blocked_push "$head" 'check out the commit being pushed'
expect_runs 3

echo new >new.swift
run_local reuse
expect_runs 4
git add new.swift
git -c user.name=Test -c user.email=test@example.invalid commit -qm addition \
    -m 'Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>'
run_local reuse
expect_runs 4
chmod +x new.swift
run_local reuse
expect_runs 5
rm new.swift
run_local reuse
expect_runs 6
ln -s source.swift new.swift
run_local reuse
expect_runs 7

mkdir ignored
echo artifact >ignored/build
run_local reuse
expect_runs 7
printf '{"devices":{"ios":[{"udid":"iphone","name":"iPhone","isAvailable":true,"state":"Shutdown"}]}}\n' \
    >"$test_dir/devices"
run_local reuse
expect_runs 7
printf '2\n' >"$test_dir/tool-version"
run_local reuse
expect_runs 8
printf '{"runtimes":[{"identifier":"ios","version":"27.3","buildversion":"2","isAvailable":true}]}\n' \
    >"$test_dir/runtimes"
run_local reuse
expect_runs 9
export EASYFIN_IOS_WAIT_FOR_BOOT=1
run_local reuse
expect_runs 10

touch "$test_dir/fail"
if xcrun bash Scripts/validate-local.sh fresh >"$test_dir/output" 2>&1; then
    echo "Expected failed validation to fail." >&2
    exit 1
fi
expect_runs 11
if [[ -e .git/easyfin-validation-success ]]; then
    echo "Failed validation must invalidate previous success." >&2
    exit 1
fi
rm "$test_dir/fail"
run_local reuse
expect_runs 12
printf 'invalid receipt\n' >.git/easyfin-validation-success
run_local reuse
expect_runs 13

touch "$test_dir/mutate"
run_local fresh
expect_runs 14
if [[ -e .git/easyfin-validation-success ]]; then
    echo "Changed inputs during validation must not produce a reusable success." >&2
    exit 1
fi
rm "$test_dir/mutate"
run_local reuse
expect_runs 15
run_local reuse
expect_runs 15
git add .
git -c user.name=Test -c user.email=test@example.invalid commit -qm final \
    -m 'Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>'
git init --bare -q "$test_dir/remote.git"
git remote add origin "$test_dir/remote.git"
git config core.hooksPath .githooks
git push -u origin feature/test >"$test_dir/output" 2>&1 || {
    cat "$test_dir/output" >&2
    exit 1
}
expect_runs 15
grep -q 'Reusing successful full local validation' "$test_dir/output"

echo outside >"$test_dir/external.swift"
ln -s "$test_dir/external.swift" external.swift
run_local reuse
expect_runs 16
echo changed >>"$test_dir/external.swift"
run_local reuse
expect_runs 17
touch "$test_dir/fail"
echo invalidates-receipt >>source.swift
if xcrun bash Scripts/validate-local.sh reuse >"$test_dir/output" 2>&1; then
    echo "Expected a failed cache-miss validation to fail." >&2
    exit 1
fi
expect_runs 18
[[ ! -e .git/easyfin-validation-success ]]
rm "$test_dir/fail"
run_local reuse
expect_runs 19
printf 'invalid JSON\n' >"$test_dir/runtimes"
if xcrun bash Scripts/validate-local.sh reuse >"$test_dir/output" 2>&1; then
    echo "Expected invalid tool output to fail rather than reuse success." >&2
    exit 1
fi
expect_runs 19
[[ ! -e .git/easyfin-validation-success ]]
echo "Local validation reuse checks passed."
