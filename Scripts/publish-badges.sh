#!/usr/bin/env bash

# Replaces the README's badge files on the badges branch with the results of a validation run of main.

set -euo pipefail

if [[ $# -lt 3 ]]; then
    echo "Usage: $0 COVERAGE BUILD_RESULT TEST_RESULT..." >&2
    exit 1
fi

coverage="$1"
build_result="$2"
shift 2

tests_result=success
for result in "$build_result" "$@"; do
    case "$result" in
        success | failure) ;;
        *)
            echo "Keeping the current badges because a job ended as: ${result:-unknown}"
            exit 0
            ;;
    esac
done
for result in "$@"; do
    [[ "$result" == success ]] || tests_result=failure
done

badge() {
    jq -n --arg label "$1" --arg message "$2" --arg color "$3" \
        '{schemaVersion: 1, label: $label, message: $message, color: $color}' |
        git hash-object -w --stdin
}

result_badge() {
    if [[ "$2" == success ]]; then
        badge "$1" passing brightgreen
    else
        badge "$1" failing red
    fi
}

build="$(result_badge build "$build_result")"
tests="$(result_badge tests "$tests_result")"
if [[ ! "$coverage" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
    coverage_file="$(badge "core coverage" unknown lightgrey)"
elif awk -v coverage="$coverage" 'BEGIN { exit !(coverage >= 85) }'; then
    coverage_file="$(badge "core coverage" "$coverage%" brightgreen)"
else
    coverage_file="$(badge "core coverage" "$coverage%" red)"
fi

tree="$(
    printf '100644 blob %s\t%s\n' \
        "$build" build.json "$coverage_file" coverage.json "$tests" tests.json |
        git mktree
)"
commit="$(
    GIT_AUTHOR_NAME="github-actions[bot]" GIT_COMMITTER_NAME="github-actions[bot]" \
        GIT_AUTHOR_EMAIL="41898282+github-actions[bot]@users.noreply.github.com" \
        GIT_COMMITTER_EMAIL="41898282+github-actions[bot]@users.noreply.github.com" \
        git commit-tree "$tree" -m "Update badges"
)"
# The branch only ever holds the latest results, so each update replaces it.
git push --quiet --force origin "$commit:refs/heads/badges"
echo "Badges updated."
