#!/usr/bin/env bash

# Keeps one open issue while nightly validation is failing, and closes it once a nightly run passes.

set -euo pipefail

if [[ $# -ne 2 ]]; then
    echo "Usage: $0 RESULT RUN_URL" >&2
    exit 1
fi

result="$1"
run_url="$2"
title="Nightly validation is failing"
issue="$(
    gh issue list --state open --author "github-actions[bot]" --limit 100 --json number,title |
        jq -r --arg title "$title" '[.[] | select(.title == $title)][0].number // empty'
)"

case "$result" in
    success)
        if [[ -n "$issue" ]]; then
            gh issue close "$issue" --comment "Nightly validation passed: $run_url"
        fi
        ;;
    failure)
        if [[ -n "$issue" ]]; then
            gh issue comment "$issue" --body "Nightly validation failed again: $run_url"
        else
            gh issue create --title "$title" \
                --body "The scheduled validation of \`main\` failed: $run_url

Test results are attached to that run for seven days. This issue closes automatically after a nightly run passes."
        fi
        ;;
    *)
        echo "Nothing to report for result: $result"
        ;;
esac
