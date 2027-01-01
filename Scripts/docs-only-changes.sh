#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 2 || ! "$1" =~ ^[0-9a-f]{40}$ || ! "$2" =~ ^[0-9a-f]{40}$ ]]; then
    echo "Usage: $0 BASE_COMMIT HEAD_COMMIT" >&2
    exit 1
fi

base="$1"
head="$2"
if ! git merge-base --is-ancestor "$base" "$head"; then
    echo "The base commit must be an ancestor of the checked-out commit." >&2
    exit 1
fi

changes="$(mktemp "${TMPDIR:-/tmp}/cinewisp-docs-changes.XXXXXX")"
trap 'rm -f "$changes"' EXIT
git diff --no-renames --name-status -z "$base" "$head" -- >"$changes"

found=false
while IFS= read -r -d '' status && IFS= read -r -d '' path; do
    found=true
    case "$status:$path" in
        [AMD]:README.md | [AMD]:docs/.nojekyll | [AMD]:docs/client-feature-checklist.md | \
        [AMD]:docs/development.md | [AMD]:docs/images/*.jpg | [AMD]:docs/index.html | \
        [AMD]:docs/mac-app-design.md | [AMD]:docs/privacy.html | [AMD]:docs/recommended-features.md | \
        [AMD]:docs/releasing.md | [AMD]:docs/site.css | [AMD]:docs/where-code-belongs.md)
            for commit in "$base" "$head"; do
                mode="$(git ls-tree "$commit" -- "$path" | cut -d ' ' -f 1)"
                if [[ -n "$mode" && "$mode" != 100644 ]]; then
                    echo false
                    exit 0
                fi
            done
            ;;
        *)
            echo false
            exit 0
            ;;
    esac
done <"$changes"

echo "$found"
