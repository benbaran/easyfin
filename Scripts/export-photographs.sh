#!/usr/bin/env bash
# Saves the pictures of the main screens from a test result, named after the screen they show.

set -euo pipefail

if [[ $# -ne 2 ]]; then
    echo "Usage: $0 RESULT_BUNDLE FOLDER" >&2
    exit 1
fi
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/cinewisp-photographs.XXXXXX")"
trap 'rm -rf "$work_dir"' EXIT

xcrun xcresulttool export attachments --path "$1" --output-path "$work_dir" >/dev/null
mkdir -p "$2"
count=0
while IFS=$'\t' read -r file name; do
    # A test that ran again took its pictures again, and the last ones count.
    cp "$work_dir/$file" "$2/$name.png"
    count=$((count + 1))
done < <(
    jq -r '[.[].attachments[] | select(.suggestedHumanReadableName | startswith("photograph-"))] | sort_by(.timestamp) | .[] |
        [.exportedFileName, (.suggestedHumanReadableName | ltrimstr("photograph-") | split("_")[0])] | @tsv' \
        "$work_dir/manifest.json"
)
if [[ "$count" == 0 ]]; then
    echo "The test result holds no pictures of the main screens." >&2
    exit 1
fi
echo "Saved $count pictures in $2."
