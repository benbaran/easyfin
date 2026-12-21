#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
checker="$repo_root/Scripts/check-validation-results.sh"

bash "$checker" success success success success >/dev/null
for results in "failure success success success" "success failure success success" \
    "success success failure success" "success success success failure" \
    "skipped success success success" "success cancelled success success" \
    "success success skipped success" "success success success skipped"; do
    read -r core ios_long ios_rest tvos <<<"$results"
    if bash "$checker" "$core" "$ios_long" "$ios_rest" "$tvos" >/dev/null 2>&1; then
        echo "Expected validation to reject: $results" >&2
        exit 1
    fi
done
if bash "$checker" success success success >/dev/null 2>&1; then
    echo "Expected validation to reject missing results." >&2
    exit 1
fi
echo "Validation result checks passed."
