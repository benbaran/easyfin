#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/cinewisp-badges.XXXXXX")"
trap 'rm -rf "$work_dir"' EXIT

git init -q --bare "$work_dir/remote"
git init -q "$work_dir/clone"
cd "$work_dir/clone"
git remote add origin "$work_dir/remote"

check() {
    local expected="$1" actual
    shift
    bash "$repo_root/Scripts/publish-badges.sh" "$@" >/dev/null
    actual="$(
        for name in build tests coverage; do
            git -C "$work_dir/remote" show "badges:$name.json" | jq -r '"\(.label) \(.message) \(.color)"'
        done | paste -sd , -
    )"
    if [[ "$actual" != "$expected" ]]; then
        echo "Unexpected badges for $*: $actual" >&2
        exit 1
    fi
}

good="build passing brightgreen,tests passing brightgreen,core coverage 92.44% brightgreen"
check "$good" 92.44 success success success
check "$good" 10 success cancelled success
check "$good" 10 skipped success success
check "build passing brightgreen,tests failing red,core coverage 84.99% red" 84.99 success success failure
check "build failing red,tests passing brightgreen,core coverage 85% brightgreen" 85 failure success success
check "build passing brightgreen,tests failing red,core coverage unknown lightgrey" "" success failure success

if [[ "$(git -C "$work_dir/remote" for-each-ref --format='%(refname)')" != refs/heads/badges ||
    "$(git -C "$work_dir/remote" rev-list --count badges)" != 1 ]]; then
    echo "Expected only the badges branch to change, with one commit." >&2
    exit 1
fi
echo "Badge checks passed."
