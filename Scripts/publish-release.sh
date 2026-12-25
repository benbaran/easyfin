#!/usr/bin/env bash

# Usage: publish-release.sh VERSION BUILD
# Tags the current commit as the given build and publishes notes listing the pull requests since the last one.

set -euo pipefail

version="${1:?Usage: publish-release.sh VERSION BUILD}"
build="${2:?Usage: publish-release.sh VERSION BUILD}"
if [[ ! "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ || ! "$build" =~ ^[0-9]+$ ]]; then
    echo "The version must look like 1.0 and the build number like 120." >&2
    exit 1
fi

tag="v$version-$build"
previous="$(gh release list --limit 1 --json tagName --jq '.[0].tagName // ""')"
if [[ "$previous" == "$tag" ]]; then
    echo "$tag is already published."
    exit 0
fi

arguments=(--target "$(git rev-parse HEAD)" --title "Cinewisp $version ($build)" --generate-notes --prerelease)
if [[ -n "$previous" ]]; then
    arguments+=(--notes-start-tag "$previous")
fi
gh release create "$tag" "${arguments[@]}"
