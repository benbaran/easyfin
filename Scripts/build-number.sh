#!/usr/bin/env bash

# Prints the build number for the current commit: how many changes `main` has had.
# It only grows, and the same commit always gets the same number.

set -euo pipefail

if [[ "$(git rev-parse --is-shallow-repository)" != false ]]; then
    echo "The full history is needed to count changes. Check out with fetch-depth: 0." >&2
    exit 1
fi
git rev-list --count --first-parent HEAD
