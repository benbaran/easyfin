#!/usr/bin/env bash

set -euo pipefail

mode="${1:-fresh}"
if [[ $# -gt 1 || ("$mode" != fresh && "$mode" != reuse) ]]; then
    echo "Usage: $0 [fresh|reuse]" >&2
    exit 1
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"
git_exec_path="$(git --exec-path)"
# Git prepends its helper directory for hooks; match it for manual validation.
if [[ "$PATH" != "$git_exec_path:"* ]]; then
    export PATH="$git_exec_path:$PATH"
fi
receipt="$(git rev-parse --git-path easyfin-validation-success)"
receipt_tmp=""
cleanup() {
    local status=$?
    if [[ "$status" != 0 ]]; then
        rm -f "$receipt"
    fi
    if [[ -n "$receipt_tmp" ]]; then
        rm -f "$receipt_tmp"
    fi
}
trap cleanup EXIT

fingerprint() {
    # Bash otherwise clears errexit inside the command substitutions below.
    set -e
    {
        printf '%s\n' 'easyfin-full-validation-v1'
        # Ignore invocation bookkeeping, not build or test configuration.
        env | LC_ALL=C sort | sed -E \
            '/^(_|SHLVL|PWD|OLDPWD|MANPATH|GIT_PREFIX|GIT_EXEC_PATH|MAKEFLAGS|MAKELEVEL|MFLAGS|MAKE_TERMOUT|MAKE_TERMERR)=/d'
        printf '%s\n' "$BASH_VERSION"
        uname -m
        /usr/bin/sw_vers
        for tool in bash git swift swiftlint xcodebuild xcrun jq; do
            command -v "$tool"
        done
        git --version
        git --exec-path
        swift --version
        swiftlint version
        jq --version
        xcode-select -p
        xcodebuild -version
        xcodebuild -showsdks
        xcrun --find swift
        xcrun simctl list runtimes -j | jq -Sc \
            '.runtimes | map({identifier, version, buildversion, isAvailable}) | sort_by(.identifier)'
        xcrun simctl list devices available -j | jq -Sc \
            '[.devices | to_entries[] | {runtime: .key, devices:
              [.value[] | {udid, name, isAvailable}] | sort_by(.udid)}] | sort_by(.runtime)'
        git ls-files --cached --others --exclude-standard -z | LC_ALL=C sort -zu |
            while IFS= read -r -d '' path; do
                printf '%s\0' "$path"
                if [[ -L "$path" ]]; then
                    printf 'symlink\0'
                    readlink "$path"
                    if [[ -f "$path" ]]; then
                        git hash-object --no-filters -- "$path"
                    elif [[ -e "$path" ]]; then
                        echo "Cannot fingerprint a symlink to a non-file: $path" >&2
                        return 1
                    fi
                elif [[ -f "$path" ]]; then
                    if [[ -x "$path" ]]; then
                        printf 'executable\0'
                    else
                        printf 'file\0'
                    fi
                    git hash-object --no-filters -- "$path"
                elif [[ ! -e "$path" ]]; then
                    printf 'deleted\0'
                else
                    echo "Cannot fingerprint validation input: $path" >&2
                    return 1
                fi
            done
    } | shasum -a 256 | awk '{print $1}'
}

before="$(fingerprint)"
if [[ "$mode" == reuse && -f "$receipt" && "$(cat "$receipt")" == "$before" ]]; then
    echo "==> Reusing successful full local validation for unchanged files and environment"
    exit 0
fi

rm -f "$receipt"
bash "$repo_root/Scripts/validate.sh"
after="$(fingerprint)"
if [[ "$after" != "$before" ]]; then
    echo "==> Validation passed, but inputs changed during the run; success will not be reused"
    exit 0
fi

receipt_tmp="$(mktemp "${receipt}.XXXXXX")"
printf '%s\n' "$after" >"$receipt_tmp"
mv "$receipt_tmp" "$receipt"
receipt_tmp=""
echo "==> Recorded successful full local validation for the next unchanged push"
