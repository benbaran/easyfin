#!/usr/bin/env bash
# Says how much of the app's code its own tests reach. Screens are left out, because the UI tests check those.

set -euo pipefail

if [[ $# -ne 1 ]]; then
    echo "Usage: $0 RESULT_BUNDLE" >&2
    exit 1
fi

files="$(
    xcrun xccov view --report --json "$1" | jq -r '
        .targets[] | select(.name == "Cinewisp.app") | .files[] |
        select(.path | test("/Shared/") and (test("/Shared/Demo/") | not)) |
        [.path, .coveredLines, .executableLines] | @tsv
    ' | while IFS=$'\t' read -r path covered lines; do
        grep -q '^import SwiftUI' "$path" || printf '%s\t%s\t%s\n' "$(basename "$path")" "$covered" "$lines"
    done
)"
if [[ -z "$files" ]]; then
    echo "The results hold no app code." >&2
    exit 1
fi
report="$(
    awk -F '\t' '{ covered += $2; lines += $3 }
        END { printf "App model line coverage: %.1f%%\n\nLeast tested:\n\n", 100 * covered / lines }' <<<"$files"
    awk -F '\t' '$3 >= 20 { printf "%.1f\t- %s: %.1f%% of %d lines\n", 100 * $2 / $3, $1, 100 * $2 / $3, $3 }' <<<"$files" |
        sort -n | sed -n '1,8p' | cut -f 2
)"
printf '%s\n' "$report"
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    printf '### App tests\n\n%s\n\n' "$report" >>"$GITHUB_STEP_SUMMARY"
fi
