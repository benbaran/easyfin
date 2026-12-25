#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

ruby "$repo_root/Scripts/validate-release-configuration.rb" "$repo_root"

archive_dir="$(mktemp -d "${TMPDIR:-/tmp}/cinewisp-release.XXXXXX")"
trap 'rm -rf "$archive_dir"' EXIT

archive_app() {
    local scheme="$1"
    local platform="$2"
    local sdk_prefix="$3"
    local archive="$archive_dir/$scheme.xcarchive"
    local info="$archive/Products/Applications/$scheme.app/Info.plist"
    local sdk

    echo "==> Archiving $scheme for $platform without signing"
    xcodebuild -quiet \
        -project Cinewisp.xcodeproj \
        -scheme "$scheme" \
        -configuration Release \
        -destination "generic/platform=$platform" \
        -archivePath "$archive" \
        -derivedDataPath "$archive_dir/$scheme-build" \
        archive \
        CODE_SIGNING_ALLOWED=NO \
        COMPILER_INDEX_STORE_ENABLE=NO

    sdk="$(/usr/libexec/PlistBuddy -c 'Print :DTSDKName' \
        "$info")"
    if [[ ! "$sdk" =~ ^${sdk_prefix}([0-9]+)(\.[0-9]+)*$ ]] ||
        (( 10#${BASH_REMATCH[1]} < 27 )); then
        echo "$scheme must be archived with the $platform 27 SDK or newer; found $sdk." >&2
        exit 1
    fi
    if [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$info")" != io.github.benbaran.easyfin ]]; then
        echo "$scheme archive must use io.github.benbaran.easyfin for the shared App Store listing." >&2
        exit 1
    fi
    if [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$info")" != Cinewisp ]]; then
        echo "$scheme archive must display Cinewisp." >&2
        exit 1
    fi
    if grep -rqaE 'demo-mode|ui-testing|demo-movie' "$archive/Products/Applications/$scheme.app"; then
        echo "$scheme archive must not contain the sample library used by Demo Mode and UI tests." >&2
        exit 1
    fi
    # App Store Connect rejects the Apple TV app without these, although it builds and signs.
    if [[ "$scheme" == CinewispTV ]]; then
        if ! /usr/libexec/PlistBuddy -c 'Print :TVTopShelfImage:TVTopShelfPrimaryImageWide' "$info" >/dev/null 2>&1; then
            echo "$scheme archive must include a wide Top Shelf picture." >&2
            exit 1
        fi
        if ! /usr/libexec/PlistBuddy -c 'Print :UIRequiredDeviceCapabilities' \
            "$archive/Products/Applications/$scheme.app/PlugIns/CinewispTopShelf.appex/Info.plist" 2>/dev/null |
            grep -qw arm64; then
            echo "The Top Shelf extension must require arm64." >&2
            exit 1
        fi
    fi
    echo "Verified $scheme archive SDK: $sdk"
}

archive_app Cinewisp iOS iphoneos
archive_app CinewispTV tvOS appletvos
echo "Unsigned release archive checks passed."
