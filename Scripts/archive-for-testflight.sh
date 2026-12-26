#!/usr/bin/env bash

# Usage: archive-for-testflight.sh ios|tvos OUTPUT_DIRECTORY
# Builds and checks a signed App Store package, but does not upload it. The Apple Distribution certificate
# must be in the keychain, and the profiles named below must be installed.

set -euo pipefail

usage="Usage: archive-for-testflight.sh ios|tvos OUTPUT_DIRECTORY"
platform="${1:?$usage}"
output="${2:?$usage}"
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

case "$platform" in
    ios)
        scheme=Cinewisp
        destination="generic/platform=iOS"
        ;;
    tvos)
        scheme=CinewispTV
        destination="generic/platform=tvOS"
        ;;
    *)
        echo "$usage" >&2
        exit 1
        ;;
esac

build="$(bash Scripts/build-number.sh)"
work_dir="$(mktemp -d "${TMPDIR:-/tmp}/cinewisp-testflight.XXXXXX")"
trap 'rm -rf "$work_dir"' EXIT
mkdir -p "$output"

cat >"$work_dir/signing.xcconfig" <<'EOF'
CODE_SIGN_STYLE = Manual
CODE_SIGN_IDENTITY = Apple Distribution
CINEWISP_PROFILE_Cinewisp = Cinewisp iOS App Store
CINEWISP_PROFILE_CinewispWidget = Cinewisp Widget App Store
CINEWISP_PROFILE_CinewispTV = Cinewisp EasyFinTV App Store
CINEWISP_PROFILE_CinewispTopShelf = Cinewisp EasyFinTopShelf App Store
PROVISIONING_PROFILE_SPECIFIER = $(CINEWISP_PROFILE_$(TARGET_NAME))
EOF

options="$work_dir/export.plist"
plutil -create xml1 "$options"
plutil -insert method -string app-store-connect "$options"
plutil -insert destination -string export "$options"
plutil -insert signingStyle -string manual "$options"
plutil -insert signingCertificate -string "Apple Distribution" "$options"
plutil -insert manageAppVersionAndBuildNumber -bool false "$options"
plutil -insert provisioningProfiles -dictionary "$options"
if [[ "$platform" == ios ]]; then
    plutil -insert 'provisioningProfiles.io\.github\.benbaran\.easyfin' -string "Cinewisp iOS App Store" "$options"
    plutil -insert 'provisioningProfiles.io\.github\.benbaran\.easyfin\.widget' \
        -string "Cinewisp Widget App Store" "$options"
else
    plutil -insert 'provisioningProfiles.io\.github\.benbaran\.easyfin' \
        -string "Cinewisp EasyFinTV App Store" "$options"
    plutil -insert 'provisioningProfiles.io\.github\.benbaran\.easyfin\.topshelf' \
        -string "Cinewisp EasyFinTopShelf App Store" "$options"
fi

echo "==> Archiving $scheme build $build"
xcodebuild -quiet \
    -project Cinewisp.xcodeproj \
    -scheme "$scheme" \
    -configuration Release \
    -destination "$destination" \
    -xcconfig "$work_dir/signing.xcconfig" \
    -archivePath "$work_dir/$scheme.xcarchive" \
    -derivedDataPath "$work_dir/build" \
    archive \
    CURRENT_PROJECT_VERSION="$build" \
    COMPILER_INDEX_STORE_ENABLE=NO

echo "==> Exporting $scheme"
xcodebuild -quiet -exportArchive \
    -archivePath "$work_dir/$scheme.xcarchive" \
    -exportOptionsPlist "$options" \
    -exportPath "$work_dir/export"

packages=("$work_dir/export/"*.ipa)
if [[ ${#packages[@]} != 1 || ! -f "${packages[0]}" ]]; then
    echo "Expected one exported package." >&2
    exit 1
fi
ditto -x -k "${packages[0]}" "$work_dir/package"
app="$work_dir/package/Payload/$scheme.app"
bash Scripts/check-signed-app.sh "$app"
if [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Info.plist")" != "$build" ]]; then
    echo "$scheme must be exported as build $build." >&2
    exit 1
fi
cp "${packages[0]}" "$output/$scheme.ipa"
echo "Ready to upload: $output/$scheme.ipa (build $build)"
