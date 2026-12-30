#!/usr/bin/env bash
# Apple rejects apps that use certain system APIs without saying why in their privacy manifest.
# https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api

set -euo pipefail

if [[ $# -lt 3 ]] || [[ "$2" != ios && "$2" != tvos && "$2" != macos ]]; then
    echo "Usage: $0 MANIFEST ios|tvos|macos SOURCE_FOLDER..." >&2
    exit 1
fi
manifest="$1"
platform="$2"
shift 2

files=()
while IFS= read -r file; do
    # A file that's only for other devices isn't part of this app.
    case "$platform:$(head -n 1 "$file")" in
        "tvos:#if os(iOS)" | "tvos:#if os(macOS)" | "tvos:#if !os(tvOS)") continue ;;
        "ios:#if os(tvOS)" | "ios:#if os(macOS)" | "ios:#if !os(iOS)") continue ;;
        "macos:#if os(iOS)" | "macos:#if os(tvOS)" | "macos:#if !os(macOS)") continue ;;
    esac
    files+=("$file")
done < <(find "$@" -name '*.swift' | sort)
if [[ ${#files[@]} -eq 0 ]]; then
    echo "No Swift files found in: $*" >&2
    exit 1
fi

declared="$(plutil -convert json -o - "$manifest" | jq -r '.NSPrivacyAccessedAPITypes[]? | select(.NSPrivacyAccessedAPITypeReasons | length > 0) | .NSPrivacyAccessedAPIType')"
status=0
check() {
    local category="NSPrivacyAccessedAPICategory$1"
    local uses
    uses="$(grep -nE "$2" "${files[@]}" /dev/null || true)"
    if [[ -n "$uses" ]] && ! grep -Fxq "$category" <<<"$declared"; then
        echo "$manifest must declare $category, because of:" >&2
        echo "$uses" >&2
        status=1
    fi
}

check UserDefaults '\bUserDefaults\b|@AppStorage'
check DiskSpace 'volumeAvailableCapacity|volumeTotalCapacity|systemFreeSize|\.systemSize\b|\bf?statv?fs\('
check FileTimestamp '\.creationDate|\.modificationDate|[cC]ontentModificationDate|\bcreationDateKey|\b[fl]?stat\(|getattrlist'
check SystemBootTime 'systemUptime|mach_absolute_time'
check ActiveKeyboards 'activeInputModes'
exit "$status"
