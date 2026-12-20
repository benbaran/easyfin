#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
derived_data="${1:?Usage: check-privacy-manifests.sh DERIVED_DATA}"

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

check_manifest "$repo_root/EasyFin/PrivacyInfo.xcprivacy" \
    "$derived_data/ios/Build/Products/Debug-iphonesimulator/EasyFin.app/PrivacyInfo.xcprivacy"
check_manifest "$repo_root/EasyFinTopShelf/PrivacyInfo.xcprivacy" \
    "$derived_data/tvos/Build/Products/Debug-appletvsimulator/EasyFinTV.app/PrivacyInfo.xcprivacy"
check_manifest "$repo_root/EasyFinTopShelf/PrivacyInfo.xcprivacy" \
    "$derived_data/tvos/Build/Products/Debug-appletvsimulator/EasyFinTV.app/PlugIns/EasyFinTopShelf.appex/PrivacyInfo.xcprivacy"
