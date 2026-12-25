#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/cinewisp-publish-release.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT
mkdir "$test_dir/bin"

cat >"$test_dir/bin/gh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case "$1 $2" in
    "release list") echo "${MOCK_PREVIOUS:-}" ;;
    "release create") printf '%s\n' "$@" >"$MOCK_LOG" ;;
    *) echo "Unexpected gh command: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$test_dir/bin/gh"

git init -q "$test_dir/repo"
cd "$test_dir/repo"
commit() {
    git -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false \
        commit -q --allow-empty --no-verify -m "$1"
}
fail() {
    echo "$1" >&2
    exit 1
}
publish() {
    rm -f "$test_dir/log"
    PATH="$test_dir/bin:$PATH" MOCK_LOG="$test_dir/log" MOCK_PREVIOUS="$previous" \
        bash "$repo_root/Scripts/publish-release.sh" "$@" >"$test_dir/output" 2>&1
}

commit First
commit Second
[[ "$(bash "$repo_root/Scripts/build-number.sh")" == 2 ]] || fail "The build number must count changes."

previous=""
publish 1.0 2 || fail "The first release must be published."
grep -Fxq 'v1.0-2' "$test_dir/log" || fail "The tag must name the version and build."
grep -Fxq "$(git rev-parse HEAD)" "$test_dir/log" || fail "The release must point at the built commit."
if grep -Fq notes-start-tag "$test_dir/log"; then fail "The first release has nothing to start its notes from."; fi

previous="v1.0-1"
publish 1.0 2 || fail "A later release must be published."
grep -Fxq 'v1.0-1' "$test_dir/log" || fail "Notes must start after the previous release."

previous="v1.0-2"
publish 1.0 2 || fail "Publishing the same build again must be harmless."
[[ ! -e "$test_dir/log" ]] || fail "The same build must not be published twice."

if publish 1.0 "2; echo"; then fail "An invalid build number must be rejected."; fi

git clone -q --depth 1 "file://$test_dir/repo" "$test_dir/shallow"
cd "$test_dir/shallow"
if bash "$repo_root/Scripts/build-number.sh" >"$test_dir/output" 2>&1; then
    fail "A partial history must be rejected."
fi
echo "Release publishing tests passed."
