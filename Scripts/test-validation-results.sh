#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
checker="$repo_root/Scripts/check-validation-results.sh"

bash "$checker" false success skipped success success success success success >/dev/null
bash "$checker" true success success skipped skipped skipped skipped skipped >/dev/null
for results in \
    "false failure skipped success success success success success" \
    "false success success success success success success success" \
    "false success skipped failure success success success success" \
    "false success skipped success cancelled success success success" \
    "false success skipped success success skipped success success" \
    "false success skipped success success success failure success" \
    "false success skipped success success success success failure" \
    "false success skipped success success success success skipped" \
    "true success failure skipped skipped skipped skipped skipped" \
    "true success skipped skipped skipped skipped skipped skipped" \
    "true success success failure skipped skipped skipped skipped" \
    "true success success skipped cancelled skipped skipped skipped" \
    "true success success skipped skipped success skipped skipped" \
    "true success success skipped skipped skipped failure skipped" \
    "true success success skipped skipped skipped skipped success" \
    "invalid success skipped success success success success success"; do
    read -r mode changes docs core ios_long ios_rest tvos release <<<"$results"
    if bash "$checker" "$mode" "$changes" "$docs" "$core" "$ios_long" "$ios_rest" "$tvos" "$release" >/dev/null 2>&1; then
        echo "Expected validation to reject: $results" >&2
        exit 1
    fi
done
if bash "$checker" false success skipped success success success success >/dev/null 2>&1; then
    echo "Expected validation to reject missing results." >&2
    exit 1
fi
echo "Validation result checks passed."
