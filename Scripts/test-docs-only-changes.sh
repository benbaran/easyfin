#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/cinewisp-docs-classifier-test.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT
classifier="$repo_root/Scripts/docs-only-changes.sh"

git -C "$test_dir" init -q
git -C "$test_dir" config core.filemode true
mkdir -p "$test_dir/docs" "$test_dir/Sources"
printf 'readme\n' >"$test_dir/README.md"
printf 'page\n' >"$test_dir/docs/index.html"
printf 'policy\n' >"$test_dir/docs/privacy.html"
printf 'source\n' >"$test_dir/Sources/App.swift"

commit_changes() {
    git -C "$test_dir" add -A
    git -C "$test_dir" -c user.name=Test -c user.email=test@example.invalid \
        -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm "$1"
    git -C "$test_dir" rev-parse HEAD
}

classify() {
    (cd "$test_dir" && bash "$classifier" "$1" "$2")
}

assert_mode() {
    local actual
    actual="$(classify "$2" "$3")"
    if [[ "$actual" != "$1" ]]; then
        echo "Expected documentation-only classification $1, got $actual." >&2
        exit 1
    fi
}

base="$(commit_changes base)"
assert_mode false "$base" "$base"
printf 'updated\n' >>"$test_dir/README.md"
printf 'updated\n' >>"$test_dir/docs/index.html"
docs="$(commit_changes docs)"
assert_mode true "$base" "$docs"

touch "$test_dir/docs/.nojekyll"
mkdir -p "$test_dir/docs/images"
printf 'picture\n' >"$test_dir/docs/images/home.jpg"
added="$(commit_changes added)"
assert_mode true "$docs" "$added"

printf 'source change\n' >>"$test_dir/Sources/App.swift"
mixed="$(commit_changes source)"
assert_mode false "$base" "$mixed"

printf 'instructions\n' >"$test_dir/docs/AGENTS.md"
instructions="$(commit_changes instructions)"
assert_mode false "$mixed" "$instructions"

printf 'new documentation\n' >"$test_dir/docs/new-guide.md"
new_docs="$(commit_changes new-docs)"
assert_mode false "$instructions" "$new_docs"

git -C "$test_dir" rm -q docs/privacy.html
deleted="$(commit_changes deleted)"
assert_mode true "$new_docs" "$deleted"

git -C "$test_dir" mv docs/index.html Sources/index.html
renamed="$(commit_changes rename)"
assert_mode false "$deleted" "$renamed"

chmod +x "$test_dir/README.md"
executable="$(commit_changes executable)"
assert_mode false "$renamed" "$executable"

git -C "$test_dir" rm -q README.md
ln -s Sources/App.swift "$test_dir/README.md"
symlink="$(commit_changes symlink)"
assert_mode false "$executable" "$symlink"

printf 'new documentation\n' >"$test_dir/docs/"$'odd\nname.md'
unusual="$(commit_changes unusual)"
assert_mode false "$symlink" "$unusual"

if classify invalid "$unusual" >/dev/null 2>&1 ||
    classify 0000000000000000000000000000000000000000 "$unusual" >/dev/null 2>&1 ||
    classify "$unusual" "$base" >/dev/null 2>&1; then
    echo "Expected invalid or unrelated base commits to fail." >&2
    exit 1
fi
echo "Documentation change classification tests passed."
