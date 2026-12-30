#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
derived_data="${1:?Usage: check-privacy-manifests.sh DERIVED_DATA}"
mode="${2:-all}"
if [[ $# -gt 2 ]] || [[ "$mode" != all && "$mode" != ios && "$mode" != tvos ]]; then
    echo "Usage: $0 DERIVED_DATA [all|ios|tvos]" >&2
    exit 1
fi

check_manifest() {
    local source="$1"
    local bundled="$2"
    if [[ ! -f "$bundled" ]]; then
        echo "Required privacy manifest is missing: $bundled" >&2
        exit 1
    fi
    local expected
    local actual
    expected="$(plutil -convert json -o - "$source" | jq -cS .)"
    actual="$(plutil -convert json -o - "$bundled" | jq -cS .)"
    if [[ "$expected" != "$actual" ]]; then
        echo "Bundled privacy manifest differs from its source: $bundled" >&2
        exit 1
    fi
    echo "Verified privacy manifest: $bundled"
}

declares() {
    local manifest="$1" platform="$2"
    shift 2
    bash "$repo_root/Scripts/check-declared-apis.sh" "$repo_root/$manifest" "$platform" "${@/#/$repo_root/}"
}

if [[ "$mode" == all || "$mode" == ios ]]; then
    declares iOS/PrivacyInfo.xcprivacy ios iOS iOSAndTV Shared Sources
    # The widget and the Top Shelf link the shared package too.
    declares CinewispWidget/PrivacyInfo.xcprivacy ios CinewispWidget Sources
    check_manifest "$repo_root/iOS/PrivacyInfo.xcprivacy" \
        "$derived_data/ios/Build/Products/Debug-iphonesimulator/Cinewisp.app/PrivacyInfo.xcprivacy"
    check_manifest "$repo_root/CinewispWidget/PrivacyInfo.xcprivacy" \
        "$derived_data/ios/Build/Products/Debug-iphonesimulator/Cinewisp.app/PlugIns/CinewispWidget.appex/PrivacyInfo.xcprivacy"
fi
if [[ "$mode" == all || "$mode" == tvos ]]; then
    declares tvOS/PrivacyInfo.xcprivacy tvos tvOS iOSAndTV Shared Sources
    declares CinewispTopShelf/PrivacyInfo.xcprivacy tvos CinewispTopShelf Sources
    check_manifest "$repo_root/tvOS/PrivacyInfo.xcprivacy" \
        "$derived_data/tvos/Build/Products/Debug-appletvsimulator/CinewispTV.app/PrivacyInfo.xcprivacy"
    check_manifest "$repo_root/CinewispTopShelf/PrivacyInfo.xcprivacy" \
        "$derived_data/tvos/Build/Products/Debug-appletvsimulator/CinewispTV.app/PlugIns/CinewispTopShelf.appex/PrivacyInfo.xcprivacy"
fi
