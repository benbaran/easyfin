#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/cinewisp-privacy-test.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT

ios_manifest="$test_dir/ios/Build/Products/Debug-iphonesimulator/Cinewisp.app/PrivacyInfo.xcprivacy"
widget_manifest="$(dirname "$ios_manifest")/PlugIns/CinewispWidget.appex/PrivacyInfo.xcprivacy"
tv_manifest="$test_dir/tvos/Build/Products/Debug-appletvsimulator/CinewispTV.app/PrivacyInfo.xcprivacy"
extension_manifest="$test_dir/tvos/Build/Products/Debug-appletvsimulator/CinewispTV.app/PlugIns/CinewispTopShelf.appex/PrivacyInfo.xcprivacy"
for manifest in "$ios_manifest" "$widget_manifest" "$tv_manifest" "$extension_manifest"; do
    mkdir -p "$(dirname "$manifest")"
done
cp "$repo_root/Cinewisp/PrivacyInfo.xcprivacy" "$ios_manifest"
cp "$repo_root/CinewispWidget/PrivacyInfo.xcprivacy" "$widget_manifest"
cp "$repo_root/CinewispTopShelf/PrivacyInfo.xcprivacy" "$tv_manifest"
cp "$repo_root/CinewispTopShelf/PrivacyInfo.xcprivacy" "$extension_manifest"

bash "$repo_root/Scripts/check-privacy-manifests.sh" "$test_dir" >"$test_dir/output" 2>&1
for manifest in "$ios_manifest" "$widget_manifest" "$tv_manifest" "$extension_manifest"; do
    mv "$manifest" "$manifest.saved"
    if bash "$repo_root/Scripts/check-privacy-manifests.sh" "$test_dir" >"$test_dir/output" 2>&1; then
        echo "Expected validation to reject missing manifest: $manifest" >&2
        exit 1
    fi
    grep -Fq "Required privacy manifest is missing: $manifest" "$test_dir/output"
    mv "$manifest.saved" "$manifest"
done

mv "$tv_manifest" "$tv_manifest.saved"
bash "$repo_root/Scripts/check-privacy-manifests.sh" "$test_dir" ios >"$test_dir/output" 2>&1
if bash "$repo_root/Scripts/check-privacy-manifests.sh" "$test_dir" tvos >"$test_dir/output" 2>&1; then
    echo "Expected tvOS validation to reject a missing app manifest." >&2
    exit 1
fi
grep -Fq "Required privacy manifest is missing: $tv_manifest" "$test_dir/output"
mv "$tv_manifest.saved" "$tv_manifest"

mv "$extension_manifest" "$extension_manifest.saved"
if bash "$repo_root/Scripts/check-privacy-manifests.sh" "$test_dir" tvos >"$test_dir/output" 2>&1; then
    echo "Expected tvOS validation to reject a missing extension manifest." >&2
    exit 1
fi
grep -Fq "Required privacy manifest is missing: $extension_manifest" "$test_dir/output"
mv "$extension_manifest.saved" "$extension_manifest"

mv "$ios_manifest" "$ios_manifest.saved"
bash "$repo_root/Scripts/check-privacy-manifests.sh" "$test_dir" tvos >"$test_dir/output" 2>&1
if bash "$repo_root/Scripts/check-privacy-manifests.sh" "$test_dir" ios >"$test_dir/output" 2>&1; then
    echo "Expected iOS validation to reject a missing app manifest." >&2
    exit 1
fi
grep -Fq "Required privacy manifest is missing: $ios_manifest" "$test_dir/output"
mv "$ios_manifest.saved" "$ios_manifest"

plutil -remove NSPrivacyAccessedAPITypes "$extension_manifest"
if bash "$repo_root/Scripts/check-privacy-manifests.sh" "$test_dir" >"$test_dir/output" 2>&1; then
    echo "Expected validation to reject incorrect extension declarations." >&2
    exit 1
fi
grep -Fq "Bundled privacy manifest differs from its source: $extension_manifest" "$test_dir/output"
if bash "$repo_root/Scripts/check-privacy-manifests.sh" "$test_dir" tvos >"$test_dir/output" 2>&1; then
    echo "Expected tvOS validation to reject incorrect extension declarations." >&2
    exit 1
fi
grep -Fq "Bundled privacy manifest differs from its source: $extension_manifest" "$test_dir/output"
if bash "$repo_root/Scripts/check-privacy-manifests.sh" "$test_dir" invalid >"$test_dir/output" 2>&1; then
    echo "Expected validation to reject an invalid platform." >&2
    exit 1
fi

sources="$test_dir/sources"
mkdir "$sources"
printf '#if os(iOS)\nlet key = URLResourceKey.volumeAvailableCapacityKey\n#endif\n' >"$sources/Space.swift"
printf 'let defaults = UserDefaults.standard\n' >"$sources/Settings.swift"
check_apis=(bash "$repo_root/Scripts/check-declared-apis.sh")
"${check_apis[@]}" "$repo_root/Cinewisp/PrivacyInfo.xcprivacy" ios "$sources"
"${check_apis[@]}" "$repo_root/CinewispTopShelf/PrivacyInfo.xcprivacy" tvos "$sources"
if "${check_apis[@]}" "$repo_root/CinewispWidget/PrivacyInfo.xcprivacy" ios "$sources" >"$test_dir/output" 2>&1; then
    echo "Expected validation to reject an API that isn't declared." >&2
    exit 1
fi
grep -Fq "must declare NSPrivacyAccessedAPICategoryDiskSpace" "$test_dir/output"
if "${check_apis[@]}" "$repo_root/CinewispTopShelf/PrivacyInfo.xcprivacy" watchos "$sources" >"$test_dir/output" 2>&1; then
    echo "Expected validation to reject an unknown platform." >&2
    exit 1
fi

# Files shared by iPhone, iPad, and Mac count for those, and not for Apple TV.
printf '#if !os(tvOS)\nlet key = URLResourceKey.volumeAvailableCapacityKey\n#endif\n' >"$sources/Space.swift"
"${check_apis[@]}" "$repo_root/CinewispTopShelf/PrivacyInfo.xcprivacy" tvos "$sources"
for platform in ios macos; do
    "${check_apis[@]}" "$repo_root/Cinewisp/PrivacyInfo.xcprivacy" "$platform" "$sources"
    if "${check_apis[@]}" "$repo_root/CinewispWidget/PrivacyInfo.xcprivacy" "$platform" "$sources" >"$test_dir/output" 2>&1; then
        echo "Expected $platform validation to reject an API that isn't declared." >&2
        exit 1
    fi
    grep -Fq "must declare NSPrivacyAccessedAPICategoryDiskSpace" "$test_dir/output"
done

echo "Privacy manifest validation tests passed."
