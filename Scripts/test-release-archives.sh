#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/cinewisp-release-test.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT
mkdir "$test_dir/bin"

cat >"$test_dir/bin/xcodebuild" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
scheme=""
platform=""
configuration=""
archive=""
signing=""
action=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        -scheme) scheme="$2"; shift ;;
        -destination) platform="$2"; shift ;;
        -configuration) configuration="$2"; shift ;;
        -archivePath) archive="$2"; shift ;;
        CODE_SIGNING_ALLOWED=NO) signing=NO ;;
        archive) action=archive ;;
    esac
    shift
done
if [[ "$configuration" != Release || "$signing" != NO || "$action" != archive || -z "$archive" ]]; then
    echo "Release archive arguments are incorrect." >&2
    exit 1
fi
case "$scheme:$platform" in
    Cinewisp:generic/platform=iOS) sdk=iphoneos27.2 ;;
    CinewispTV:generic/platform=tvOS) sdk=appletvos27.2 ;;
    CinewispMac:generic/platform=macOS) sdk=macosx27.2 ;;
    *) echo "Unexpected scheme or platform." >&2; exit 1 ;;
esac
echo "$scheme" >>"$MOCK_LOG"
if [[ "${MOCK_CASE:-}" == fail-tvos && "$scheme" == CinewispTV ]]; then
    exit 1
fi
if [[ "${MOCK_CASE:-}" == old-sdk && "$scheme" == Cinewisp ]]; then
    sdk=iphoneos26.5
fi
if [[ "${MOCK_CASE:-}" == wrong-platform && "$scheme" == CinewispTV ]]; then
    sdk=iphoneos27.2
fi
if [[ "${MOCK_CASE:-}" == future-sdk ]]; then
    sdk="${sdk%27.2}28.0"
fi
if [[ "${MOCK_CASE:-}" == missing-app && "$scheme" == CinewispTV ]]; then
    exit 0
fi
app="$archive/Products/Applications/${scheme%Mac}.app"
contents="$app"
[[ "$scheme" != CinewispMac ]] || contents="$app/Contents"
mkdir -p "$contents"
/usr/libexec/PlistBuddy -c "Add :DTSDKName string $sdk" "$contents/Info.plist" >/dev/null
bundle_id=io.github.benbaran.easyfin
display_name=Cinewisp
if [[ "${MOCK_CASE:-}" == wrong-bundle-id && "$scheme" == CinewispTV ]]; then
    bundle_id=io.github.benbaran.easyfin.tv
fi
if [[ "${MOCK_CASE:-}" == wrong-display-name && "$scheme" == CinewispTV ]]; then
    display_name='Previous App'
fi
/usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string $bundle_id" "$contents/Info.plist" >/dev/null
/usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string $display_name" "$contents/Info.plist" >/dev/null
if [[ "$scheme" == CinewispMac && "${MOCK_CASE:-}" != no-category ]]; then
    /usr/libexec/PlistBuddy -c "Add :LSApplicationCategoryType string public.app-category.entertainment" \
        "$contents/Info.plist" >/dev/null
fi
if [[ "$scheme" == CinewispTV ]]; then
    extension="$app/PlugIns/CinewispTopShelf.appex"
    mkdir -p "$extension"
    if [[ "${MOCK_CASE:-}" != no-top-shelf-image ]]; then
        /usr/libexec/PlistBuddy -c "Add :TVTopShelfImage:TVTopShelfPrimaryImageWide string Wide" "$app/Info.plist" >/dev/null
    fi
    capability=arm64
    [[ "${MOCK_CASE:-}" == no-capability ]] && capability=armv7
    /usr/libexec/PlistBuddy -c "Add :UIRequiredDeviceCapabilities array" \
        -c "Add :UIRequiredDeviceCapabilities:0 string $capability" "$extension/Info.plist" >/dev/null
fi
if [[ "${MOCK_CASE:-}" == sample-library && "$scheme" == CinewispTV ]]; then
    printf 'binary\0-demo-mode\0' >"$app/$scheme"
fi
EOF
chmod +x "$test_dir/bin/xcodebuild"

run_case() {
    local name="$1"
    local expected="$2"
    local output="$test_dir/$name.output"
    local log="$test_dir/$name.log"
    if PATH="$test_dir/bin:$PATH" MOCK_LOG="$log" MOCK_CASE="$name" \
        bash "$repo_root/Scripts/validate-release.sh" >"$output" 2>&1; then
        if [[ "$expected" != success ]]; then
            echo "$name: expected archive validation to fail." >&2
            exit 1
        fi
    elif [[ "$expected" == success ]]; then
        cat "$output" >&2
        echo "$name: expected archive validation to succeed." >&2
        exit 1
    fi
}

run_case success success
if [[ "$(cat "$test_dir/success.log")" != $'Cinewisp\nCinewispTV\nCinewispMac' ]]; then
    echo "The archives of all three apps must be built." >&2
    exit 1
fi
run_case old-sdk failure
grep -Fq 'must be archived with the iOS 27 SDK or newer' "$test_dir/old-sdk.output"
run_case wrong-platform failure
grep -Fq 'must be archived with the tvOS 27 SDK or newer' "$test_dir/wrong-platform.output"
run_case future-sdk success
run_case missing-app failure
run_case fail-tvos failure
run_case wrong-bundle-id failure
grep -Fq 'archive must use io.github.benbaran.easyfin' "$test_dir/wrong-bundle-id.output"
run_case wrong-display-name failure
grep -Fq 'archive must display Cinewisp' "$test_dir/wrong-display-name.output"
run_case sample-library failure
grep -Fq 'must not contain the sample library' "$test_dir/sample-library.output"
run_case no-top-shelf-image failure
grep -Fq 'must include a wide Top Shelf picture' "$test_dir/no-top-shelf-image.output"
run_case no-capability failure
grep -Fq 'must require arm64' "$test_dir/no-capability.output"
run_case no-category failure
grep -Fq 'must name its App Store category' "$test_dir/no-category.output"
echo "Release archive validation tests passed."
