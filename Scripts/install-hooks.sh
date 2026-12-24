#!/usr/bin/env bash

set -euo pipefail

repo_root="$(git rev-parse --show-toplevel)"
cd "$repo_root"

current_hooks_path="$(git config --get core.hooksPath || true)"
if [[ -n "$current_hooks_path" && "$current_hooks_path" != ".githooks" ]]; then
    echo "Cannot install Cinewisp hooks: core.hooksPath is already '$current_hooks_path'." >&2
    echo "Move or merge the existing hooks, then rerun this command." >&2
    exit 1
fi

git config core.hooksPath .githooks
echo "Cinewisp main-branch protection hook installed."
