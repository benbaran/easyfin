#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/easyfin-privacy-test.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT

ios_manifest="$test_dir/ios/Build/Products/Debug-iphonesimulator/EasyFin.app/PrivacyInfo.xcprivacy"
tv_manifest="$test_dir/tvos/Build/Products/Debug-appletvsimulator/EasyFinTV.app/PrivacyInfo.xcprivacy"
extension_manifest="$test_dir/tvos/Build/Products/Debug-appletvsimulator/EasyFinTV.app/PlugIns/EasyFinTopShelf.appex/PrivacyInfo.xcprivacy"
for manifest in "$ios_manifest" "$tv_manifest" "$extension_manifest"; do
    mkdir -p "$(dirname "$manifest")"
done
cp "$repo_root/EasyFin/PrivacyInfo.xcprivacy" "$ios_manifest"
cp "$repo_root/EasyFinTopShelf/PrivacyInfo.xcprivacy" "$tv_manifest"
cp "$repo_root/EasyFinTopShelf/PrivacyInfo.xcprivacy" "$extension_manifest"

bash "$repo_root/Scripts/check-privacy-manifests.sh" "$test_dir" >"$test_dir/output" 2>&1
for manifest in "$ios_manifest" "$tv_manifest" "$extension_manifest"; do
    mv "$manifest" "$manifest.saved"
    if bash "$repo_root/Scripts/check-privacy-manifests.sh" "$test_dir" >"$test_dir/output" 2>&1; then
        echo "Expected validation to reject missing manifest: $manifest" >&2
        exit 1
    fi
    grep -Fq "Required privacy manifest is missing: $manifest" "$test_dir/output"
    mv "$manifest.saved" "$manifest"
done

cp "$repo_root/EasyFin/PrivacyInfo.xcprivacy" "$extension_manifest"
if bash "$repo_root/Scripts/check-privacy-manifests.sh" "$test_dir" >"$test_dir/output" 2>&1; then
    echo "Expected validation to reject incorrect extension declarations." >&2
    exit 1
fi
grep -Fq "Bundled privacy manifest differs from its source: $extension_manifest" "$test_dir/output"

echo "Privacy manifest validation tests passed."
