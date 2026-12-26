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

if [[ "$mode" == all || "$mode" == ios ]]; then
    check_manifest "$repo_root/Cinewisp/PrivacyInfo.xcprivacy" \
        "$derived_data/ios/Build/Products/Debug-iphonesimulator/Cinewisp.app/PrivacyInfo.xcprivacy"
    check_manifest "$repo_root/CinewispWidget/PrivacyInfo.xcprivacy" \
        "$derived_data/ios/Build/Products/Debug-iphonesimulator/Cinewisp.app/PlugIns/CinewispWidget.appex/PrivacyInfo.xcprivacy"
fi
if [[ "$mode" == all || "$mode" == tvos ]]; then
    check_manifest "$repo_root/CinewispTopShelf/PrivacyInfo.xcprivacy" \
        "$derived_data/tvos/Build/Products/Debug-appletvsimulator/CinewispTV.app/PrivacyInfo.xcprivacy"
    check_manifest "$repo_root/CinewispTopShelf/PrivacyInfo.xcprivacy" \
        "$derived_data/tvos/Build/Products/Debug-appletvsimulator/CinewispTV.app/PlugIns/CinewispTopShelf.appex/PrivacyInfo.xcprivacy"
fi
